import SwiftUI
import RhyviaAppShell
import RhyviaAuth
import RhyviaCore
import RhyviaNetworking
#if canImport(UIKit)
import UIKit
#endif
#if canImport(UserNotifications)
import UserNotifications
#endif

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
    @State private var pendingDeepLink: RhyviaDeepLink?
    private let environment: RhyviaEnvironment
    private let pushActor: PushTokenLifecycleActor

    init() {
        let bundle = Bundle.main
        let env = RhyviaEnvironment(
            name: (bundle.object(forInfoDictionaryKey: "RhyviaEnvironmentName") as? String) ?? "dev",
            webOrigin: (bundle.object(forInfoDictionaryKey: "RhyviaWebOrigin") as? String) ?? "https://rhyvia.app",
            supabaseURL: (bundle.object(forInfoDictionaryKey: "RhyviaSupabaseURL") as? String) ?? "",
            supabaseAnonKey: (bundle.object(forInfoDictionaryKey: "RhyviaSupabaseAnonKey") as? String) ?? "",
            oauthCallbackScheme: (bundle.object(forInfoDictionaryKey: "RhyviaOAuthScheme") as? String) ?? "rhyvia",
            supportURL: (bundle.object(forInfoDictionaryKey: "RhyviaSupportURL") as? String) ?? "",
            supportEmail: (bundle.object(forInfoDictionaryKey: "RhyviaSupportEmail") as? String) ?? ""
        )
        self.environment = env
        let appVersion = (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0.4.0"
        let apnsAvailable = env.isSupabaseConfigured
        let centerClient = SystemPushNotificationCenterClient(
            isAPNsAvailable: apnsAvailable,
            remoteRegistrationHandler: {
                #if canImport(UIKit)
                await MainActor.run {
                    UIApplication.shared.registerForRemoteNotifications()
                }
                #endif
            }
        )
        self.pushActor = PushTokenLifecycleActor(
            remote: NotificationAPIClient(environment: env, appVersion: appVersion),
            centerClient: centerClient,
            metadataStore: KeychainPushMetadataStore(),
            appVersion: appVersion
        )
    }

    var body: some Scene {
        WindowGroup {
            AdaptiveRootView(
                environment: environment,
                pushActor: pushActor,
                incomingDeepLink: $pendingDeepLink
            ) { props in
                RhyviaMapLibreView(props: props)
            }
            .task {
                #if canImport(UIKit)
                let actor = pushActor
                appDelegate.onDeviceToken = { data in
                    Task {
                        let session = await KeychainTokenStore().readSession()
                        _ = await actor.didReceiveAPNsDeviceToken(data, session: session)
                    }
                }
                appDelegate.onValidatedDeepLink = { link in
                    pendingDeepLink = link
                }
                #endif
            }
            .onOpenURL { url in
                _ = AuthCallbackParser.parse(url)
            }
        }
    }
}
