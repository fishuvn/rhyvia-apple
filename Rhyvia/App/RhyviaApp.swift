import SwiftUI
import RhyviaAppShell
import RhyviaAuth
import RhyviaCore
import RhyviaNetworking
import RhyviaPersistence
#if canImport(UIKit)
import UIKit
#endif
#if canImport(UserNotifications)
import UserNotifications
#endif

private struct AppAccountCacheWiper: AccountCacheWiper {
    func wipeAccountScopedCaches() async {
        if let container = try? RhyviaCacheStore.makeContainer(inMemory: false) {
            let store = RhyviaCacheStore(modelContainer: container)
            try? await store.wipeAccountScopedData()
        }
        await MediaImageCache.shared.clearAll()
        URLCache.shared.removeAllCachedResponses()
    }
}

#if canImport(UIKit)
@MainActor
final class RhyviaAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    var onDeviceToken: ((Data) -> Void)?
    var onValidatedDeepLink: ((RhyviaDeepLink) -> Void)?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        onDeviceToken?(deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // APNs unavailable in simulator or unprovisioned builds; app continues normally without push.
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let rawPath = response.notification.request.content.userInfo["deep_link_path"] as? String
        if let validLink = DeepLinkValidator.parse(rawPath) {
            Task { @MainActor in
                self.onValidatedDeepLink?(validLink)
            }
        }
        completionHandler()
    }
}
#endif

@main
struct RhyviaApp: App {
    #if canImport(UIKit)
    @UIApplicationDelegateAdaptor(RhyviaAppDelegate.self) private var appDelegate
    #endif
    @State private var authCoordinator: AuthSessionCoordinator
    @State private var pendingDeepLink: RhyviaDeepLink?
    private let environment: RhyviaEnvironment
    private let appVersion: String
    private let appBuild: Int
    private let pushActor: PushTokenLifecycleActor

    init() {
        let bundle = Bundle.main
        let env = RhyviaEnvironment.fromBundle(bundle)
        let resolvedVersion = RhyviaAppVersion.resolve(from: bundle)
        let resolvedBuild = RhyviaAppVersion.resolveBuild(from: bundle)
        let resolvedPushEnv = env.resolvedPushEnvironment(
            fallback: PushTokenLifecycleActor.defaultPushEnvironment
        )
        let authClient = SupabaseAuthClient(environment: env, appVersion: resolvedVersion)

        self.environment = env
        self.appVersion = resolvedVersion
        self.appBuild = resolvedBuild
        self._authCoordinator = State(
            initialValue: AuthSessionCoordinator(
                tokenStore: KeychainTokenStore(),
                refresher: authClient,
                cacheWiper: AppAccountCacheWiper(),
                codeExchanger: authClient,
                environment: env
            )
        )

        let centerClient = SystemPushNotificationCenterClient(
            isAPNsAvailable: env.isAPNsRegistrationAvailable,
            remoteRegistrationHandler: {
                #if canImport(UIKit)
                await MainActor.run {
                    UIApplication.shared.registerForRemoteNotifications()
                }
                #endif
            }
        )
        self.pushActor = PushTokenLifecycleActor(
            remote: NotificationAPIClient(environment: env, appVersion: resolvedVersion),
            centerClient: centerClient,
            metadataStore: KeychainPushMetadataStore(),
            appVersion: resolvedVersion,
            pushEnvironment: resolvedPushEnv
        )
    }

    var body: some Scene {
        WindowGroup {
            AdaptiveRootView(
                environment: environment,
                appVersion: appVersion,
                appBuild: appBuild,
                pushActor: pushActor,
                authCoordinator: authCoordinator,
                incomingDeepLink: $pendingDeepLink
            ) { props in
                RhyviaMapLibreView(props: props)
            }
            .task {
                #if canImport(UIKit)
                let actor = pushActor
                let coordinator = authCoordinator
                appDelegate.onDeviceToken = { data in
                    Task {
                        let session = await MainActor.run { coordinator.currentSession }
                        let resolvedSession: StoredAuthSession?
                        if let session {
                            resolvedSession = session
                        } else {
                            resolvedSession = await KeychainTokenStore().readSession()
                        }
                        _ = await actor.didReceiveAPNsDeviceToken(data, session: resolvedSession)
                    }
                }
                appDelegate.onValidatedDeepLink = { link in
                    pendingDeepLink = link
                }
                #endif
                await authCoordinator.restoreSession()
                _ = await pushActor.syncSession(authCoordinator.currentSession)
            }
            .onChange(of: authCoordinator.state) { _, _ in
                let activeSession = authCoordinator.currentSession
                Task {
                    _ = await pushActor.syncSession(activeSession)
                }
            }
            .onOpenURL { url in
                handleIncomingURL(url)
            }
        }
    }

    private func handleIncomingURL(_ url: URL) {
        switch IncomingURLRouter.route(url) {
        case .authCallback:
            Task {
                let outcome = await authCoordinator.handleIncomingCallback(url)
                if case .authenticated(let session) = outcome {
                    _ = await pushActor.syncSession(session)
                }
            }
        case .deepLink(let link):
            pendingDeepLink = link
        case .ignored:
            break
        }
    }
}
