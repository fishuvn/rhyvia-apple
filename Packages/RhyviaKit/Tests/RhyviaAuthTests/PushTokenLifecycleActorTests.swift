import Foundation
import Testing
import RhyviaAuth
import RhyviaCore
import RhyviaNetworking

private actor FakePushRemote: NotificationRemoteDataSource {
    var registered: [(String, PushTokenRegistrationRequest)] = []
    var unregistered: [String] = []
    var unregisterShouldFail = false

    func setUnregisterShouldFail(_ fail: Bool) {
        unregisterShouldFail = fail
    }

    func registerPushToken(
        accessToken: String,
        request: PushTokenRegistrationRequest
    ) async -> Result<String, AppError> {
        registered.append((accessToken, request))
        return .success("99999999-9999-4999-8999-999999999999")
    }

    func unregisterPushToken(
        accessToken: String,
        provider: PushProvider,
        token: String
    ) async -> Result<Void, AppError> {
        if unregisterShouldFail {
            return .failure(AppError(code: .unavailable, message: "Offline", retryable: true))
        }
        unregistered.append(token)
        return .success(())
    }

    func fetchNotifications(
        accessToken: String,
        limit: Int,
        offset: Int,
        unreadOnly: Bool
    ) async -> Result<[NotificationItem], AppError> { .success([]) }

    func markNotificationRead(
        accessToken: String,
        notificationID: String,
        readAtISO: String
    ) async -> Result<Void, AppError> { .success(()) }

    func markAllNotificationsRead(accessToken: String) async -> Result<Int, AppError> { .success(0) }

    func fetchNotificationPreferences(
        accessToken: String,
        userID: String
    ) async -> Result<NotificationPreferences, AppError> { .success(NotificationPreferences(userID: userID)) }

    func upsertNotificationPreferences(
        accessToken: String,
        preferences: NotificationPreferences
    ) async -> Result<NotificationPreferences, AppError> { .success(preferences) }
}

private actor FakePushCenter: PushNotificationCenterClient {
    nonisolated let isAPNsAvailable: Bool
    private var status: PushPermissionStatus
    private var grantOnRequest: Bool
    private(set) var requestCalls = 0
    private(set) var registerRemoteCalls = 0

    init(isAPNsAvailable: Bool = true, status: PushPermissionStatus = .notDetermined, grantOnRequest: Bool = false) {
        self.isAPNsAvailable = isAPNsAvailable
        self.status = status
        self.grantOnRequest = grantOnRequest
    }

    func setStatus(_ next: PushPermissionStatus) { status = next }
    func setGrantOnRequest(_ grant: Bool) { grantOnRequest = grant }
    func currentAuthorizationStatus() async -> PushPermissionStatus { status }

    func requestAuthorization() async -> Bool {
        requestCalls += 1
        status = grantOnRequest ? .granted : .denied
        return grantOnRequest
    }

    func triggerRemoteRegistration() async {
        registerRemoteCalls += 1
    }
}

@Suite("PushTokenLifecycleActor")
struct PushTokenLifecycleActorTests {
    private let userA = StoredAuthSession(
        userID: "11111111-1111-4111-8111-111111111111",
        accessToken: "jwt-a",
        refreshToken: "ref-a",
        expiresAtEpochSec: 2_000_000_000
    )
    private let userB = StoredAuthSession(
        userID: "22222222-2222-4222-8222-222222222222",
        accessToken: "jwt-b",
        refreshToken: "ref-b",
        expiresAtEpochSec: 2_000_000_000
    )
    private let expiredUser = StoredAuthSession(
        userID: "11111111-1111-4111-8111-111111111111",
        accessToken: "jwt-old",
        refreshToken: "ref-old",
        expiresAtEpochSec: 100
    )

    @Test("Enforces permission denial without re-prompting, hex token registration, dedupe, user switch, and cleanup")
    func fullAPNsLifecycle() async {
        let remote = FakePushRemote()
        let center = FakePushCenter(isAPNsAvailable: true, status: .notDetermined, grantOnRequest: false)
        let store = InMemoryPushMetadataStore(initial: PersistedPushMetadata(installationID: "apple-install-1234"))
        let actor = PushTokenLifecycleActor(
            remote: remote,
            centerClient: center,
            metadataStore: store,
            appVersion: "0.4.0",
            pushEnvironment: .sandbox,
            clock: { 1_000_000 }
        )

        // Initial prompt allowed -> user denies -> never re-prompts
        let initial = await actor.refreshPermissionStatus()
        #expect(initial.shouldPromptPermission == true)
        let denied = await actor.requestPermissionIfEligible(session: userA)
        #expect(denied.permissionStatus == .denied)
        #expect(denied.shouldPromptPermission == false)
        _ = await actor.requestPermissionIfEligible(session: userA)
        #expect(await center.requestCalls == 1)

        // Grant permission later -> expired session ignored -> valid session registers hex token once (deduped)
        await center.setStatus(.granted)
        let rawToken1 = Data(repeating: 0xAB, count: 32)
        let rawToken2 = Data(repeating: 0xCD, count: 32)
        _ = await actor.didReceiveAPNsDeviceToken(rawToken1, session: expiredUser)
        #expect(await remote.registered.isEmpty)

        _ = await actor.didReceiveAPNsDeviceToken(rawToken1, session: userA)
        _ = await actor.didReceiveAPNsDeviceToken(rawToken1, session: userA)
        let firstBatch = await remote.registered
        #expect(firstBatch.count == 1)
        #expect(firstBatch.first?.1.platform == .ios)
        #expect(firstBatch.first?.1.provider == .apns)
        #expect(firstBatch.first?.1.token == String(repeating: "ab", count: 32))
        #expect(firstBatch.first?.1.deviceIDHash.count == 64)

        // Token rotation and account transfer re-register cleanly
        _ = await actor.didReceiveAPNsDeviceToken(rawToken2, session: userA)
        _ = await actor.syncSession(userB)
        #expect(await remote.registered.count == 3)

        // Offline sign-out queues retryable cleanup; retry succeeds and clears pending state
        await remote.setUnregisterShouldFail(true)
        _ = await actor.cleanupBeforeSignOut(session: userB)
        #expect(await actor.snapshot.hasPendingCleanup == true)

        await remote.setUnregisterShouldFail(false)
        _ = await actor.cleanupBeforeSignOut(session: userB)
        #expect(await actor.snapshot.hasPendingCleanup == false)
        #expect(await remote.unregistered == [String(repeating: "cd", count: 32)])
    }

    @Test("Degrades safely to unavailable when APNs is not provisioned")
    func unavailableAPNs() async {
        let remote = FakePushRemote()
        let center = FakePushCenter(isAPNsAvailable: false, status: .unavailable)
        let actor = PushTokenLifecycleActor(
            remote: remote,
            centerClient: center,
            metadataStore: InMemoryPushMetadataStore(),
            appVersion: "0.4.0"
        )
        let snap = await actor.refreshPermissionStatus()
        #expect(snap.permissionStatus == .unavailable)
        #expect(snap.shouldPromptPermission == false)
    }

    @Test("Explicit Info.plist sandbox environment overrides Release production fallback for Staging builds")
    func stagingSandboxEnvironmentOverride() async {
        let resolved = PushTokenLifecycleActor.resolvePushEnvironment(
            configuredValue: "sandbox",
            fallback: .production
        )
        #expect(resolved == .sandbox)
        #expect(resolved.appleEntitlementValue == "development")

        let remote = FakePushRemote()
        let center = FakePushCenter(isAPNsAvailable: true, status: .granted)
        let actor = PushTokenLifecycleActor(
            remote: remote,
            centerClient: center,
            metadataStore: InMemoryPushMetadataStore(),
            appVersion: "0.1.0",
            pushEnvironment: resolved,
            clock: { 1_000_000 }
        )
        #expect(await actor.configuredEnvironment == .sandbox)

        let rawToken = Data(repeating: 0xEF, count: 32)
        _ = await actor.didReceiveAPNsDeviceToken(rawToken, session: userA)
        let registered = await remote.registered
        #expect(registered.count == 1)
        #expect(registered.first?.1.environment == .sandbox)
        #expect(registered.first?.1.appVersion == "0.1.0")
    }
}
