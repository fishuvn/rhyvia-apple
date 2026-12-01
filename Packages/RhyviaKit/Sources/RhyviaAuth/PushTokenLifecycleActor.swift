import Foundation
import RhyviaCore
import RhyviaNetworking
import Security
#if canImport(UserNotifications)
import UserNotifications
#endif

public struct PersistedPushMetadata: Codable, Equatable, Sendable {
    public var installationID: String
    public var permissionRequestedOnce: Bool
    public var lastRegisteredUserID: String?
    public var lastRegisteredToken: String?
    public var lastRegisteredAppVersion: String?
    public var pendingCleanupToken: String?

    public init(
        installationID: String = UUIDValidator.newID(),
        permissionRequestedOnce: Bool = false,
        lastRegisteredUserID: String? = nil,
        lastRegisteredToken: String? = nil,
        lastRegisteredAppVersion: String? = nil,
        pendingCleanupToken: String? = nil
    ) {
        self.installationID = installationID
        self.permissionRequestedOnce = permissionRequestedOnce
        self.lastRegisteredUserID = lastRegisteredUserID
        self.lastRegisteredToken = lastRegisteredToken
        self.lastRegisteredAppVersion = lastRegisteredAppVersion
        self.pendingCleanupToken = pendingCleanupToken
    }
}

public protocol PushMetadataStoring: Sendable {
    func read() async -> PersistedPushMetadata
    func write(_ metadata: PersistedPushMetadata) async
}

public actor InMemoryPushMetadataStore: PushMetadataStoring {
    private var metadata: PersistedPushMetadata

    public init(initial: PersistedPushMetadata = PersistedPushMetadata()) {
        self.metadata = initial
    }

    public func read() async -> PersistedPushMetadata {
        metadata
    }

    public func write(_ metadata: PersistedPushMetadata) async {
        self.metadata = metadata
    }
}

/// Device-only Keychain store for push registration metadata & installation UUID.
/// Never writes push tokens to UserDefaults or syncs to iCloud Keychain.
public actor KeychainPushMetadataStore: PushMetadataStoring {
    private let service: String
    private let account = "rhyvia_push_lifecycle_metadata"

    public init(service: String = "app.rhyvia.apple.push") {
        self.service = service
    }

    public func read() async -> PersistedPushMetadata {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess,
           let data = result as? Data,
           let decoded = try? JSONDecoder().decode(PersistedPushMetadata.self, from: data) {
            return decoded
        }
        let fresh = PersistedPushMetadata()
        await write(fresh)
        return fresh
    }

    public func write(_ metadata: PersistedPushMetadata) async {
        guard let encoded = try? JSONEncoder().encode(metadata) else { return }
        let baseQuery: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]
        SecItemDelete(baseQuery as CFDictionary)
        var insertQuery = baseQuery
        insertQuery[kSecValueData] = encoded
        insertQuery[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        _ = SecItemAdd(insertQuery as CFDictionary, nil)
    }
}

public protocol PushNotificationCenterClient: Sendable {
    var isAPNsAvailable: Bool { get }
    func currentAuthorizationStatus() async -> PushPermissionStatus
    func requestAuthorization() async -> Bool
    func triggerRemoteRegistration() async
}

public struct SystemPushNotificationCenterClient: PushNotificationCenterClient {
    public let isAPNsAvailable: Bool
    private let remoteRegistrationHandler: @Sendable () async -> Void

    public init(
        isAPNsAvailable: Bool = false,
        remoteRegistrationHandler: @escaping @Sendable () async -> Void = {}
    ) {
        self.isAPNsAvailable = isAPNsAvailable
        self.remoteRegistrationHandler = remoteRegistrationHandler
    }

    public func currentAuthorizationStatus() async -> PushPermissionStatus {
        guard isAPNsAvailable else { return .unavailable }
        #if canImport(UserNotifications)
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return .granted
        case .denied:
            return .denied
        case .notDetermined:
            return .notDetermined
        @unknown default:
            return .unavailable
        }
        #else
        return .unavailable
        #endif
    }

    public func requestAuthorization() async -> Bool {
        guard isAPNsAvailable else { return false }
        #if canImport(UserNotifications)
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(
            options: [.alert, .badge, .sound]
        )) ?? false
        return granted
        #else
        return false
        #endif
    }

    public func triggerRemoteRegistration() async {
        guard isAPNsAvailable else { return }
        await remoteRegistrationHandler()
    }
}

public struct PushLifecycleSnapshot: Equatable, Sendable {
    public let permissionStatus: PushPermissionStatus
    public let shouldPromptPermission: Bool
    public let providerAvailable: Bool
    public let isRegisteredForActiveSession: Bool
    public let hasPendingCleanup: Bool
    public let lastError: AppError?

    public init(
        permissionStatus: PushPermissionStatus = .notDetermined,
        shouldPromptPermission: Bool = false,
        providerAvailable: Bool = false,
        isRegisteredForActiveSession: Bool = false,
        hasPendingCleanup: Bool = false,
        lastError: AppError? = nil
    ) {
        self.permissionStatus = permissionStatus
        self.shouldPromptPermission = shouldPromptPermission
        self.providerAvailable = providerAvailable
        self.isRegisteredForActiveSession = isRegisteredForActiveSession
        self.hasPendingCleanup = hasPendingCleanup
        self.lastError = lastError
    }
}

/// Swift 6 actor coordinating Apple APNs permission, hex token formatting,
/// registration via `rpc/register_push_token`, account switch transfer,
/// and retryable sign-out cleanup via `DELETE /rest/v1/device_push_tokens`.
public actor PushTokenLifecycleActor {
    private let remote: any NotificationRemoteDataSource
    private let centerClient: any PushNotificationCenterClient
    private let metadataStore: any PushMetadataStoring
    private let appVersion: String
    private let pushEnvironment: PushEnvironment
    private let clock: @Sendable () -> TimeInterval

    private var cachedTokenHex: String?
    public private(set) var snapshot: PushLifecycleSnapshot

    public init(
        remote: any NotificationRemoteDataSource,
        centerClient: any PushNotificationCenterClient,
        metadataStore: any PushMetadataStoring,
        appVersion: String,
        pushEnvironment: PushEnvironment = PushTokenLifecycleActor.defaultPushEnvironment,
        clock: @escaping @Sendable () -> TimeInterval = { Date().timeIntervalSince1970 }
    ) {
        self.remote = remote
        self.centerClient = centerClient
        self.metadataStore = metadataStore
        self.appVersion = appVersion
        self.pushEnvironment = pushEnvironment
        self.clock = clock
        self.snapshot = PushLifecycleSnapshot(providerAvailable: centerClient.isAPNsAvailable)
    }

    public static var defaultPushEnvironment: PushEnvironment {
        #if DEBUG
        return .sandbox
        #else
        return .production
        #endif
    }

    @discardableResult
    public func refreshPermissionStatus() async -> PushLifecycleSnapshot {
        let meta = await metadataStore.read()
        let raw = await centerClient.currentAuthorizationStatus()
        let effective = resolveEffectivePermission(raw: raw, requestedOnce: meta.permissionRequestedOnce)
        let shouldPrompt = centerClient.isAPNsAvailable
            && effective == .notDetermined
            && !meta.permissionRequestedOnce
        snapshot = PushLifecycleSnapshot(
            permissionStatus: effective,
            shouldPromptPermission: shouldPrompt,
            providerAvailable: centerClient.isAPNsAvailable,
            isRegisteredForActiveSession: snapshot.isRegisteredForActiveSession,
            hasPendingCleanup: meta.pendingCleanupToken != nil,
            lastError: snapshot.lastError
        )
        return snapshot
    }

    @discardableResult
    public func requestPermissionIfEligible(session: StoredAuthSession?) async -> PushLifecycleSnapshot {
        let meta = await metadataStore.read()
        let raw = await centerClient.currentAuthorizationStatus()
        let effective = resolveEffectivePermission(raw: raw, requestedOnce: meta.permissionRequestedOnce)
        if effective == .denied || effective == .unavailable {
            return await refreshPermissionStatus()
        }
        let granted: Bool
        if effective == .granted {
            granted = true
        } else {
            granted = await centerClient.requestAuthorization()
            var updated = meta
            updated.permissionRequestedOnce = true
            await metadataStore.write(updated)
        }
        if granted {
            await centerClient.triggerRemoteRegistration()
            if let session, let tokenHex = cachedTokenHex {
                _ = await registerHexToken(tokenHex, for: session)
            }
        }
        return await refreshPermissionStatus()
    }

    @discardableResult
    public func didReceiveAPNsDeviceToken(
        _ deviceTokenData: Data,
        session: StoredAuthSession?
    ) async -> Result<Void, AppError> {
        let hex = PushTokenSecurity.formatAPNsDeviceToken(deviceTokenData)
        cachedTokenHex = hex
        guard let session else {
            return .success(())
        }
        return await registerHexToken(hex, for: session)
    }

    @discardableResult
    public func syncSession(_ session: StoredAuthSession?) async -> Result<Void, AppError> {
        guard let session, !session.isExpired(nowEpochSec: clock()) else {
            snapshot = PushLifecycleSnapshot(
                permissionStatus: snapshot.permissionStatus,
                shouldPromptPermission: snapshot.shouldPromptPermission,
                providerAvailable: centerClient.isAPNsAvailable,
                isRegisteredForActiveSession: false,
                hasPendingCleanup: snapshot.hasPendingCleanup,
                lastError: nil
            )
            return .success(())
        }
        guard let tokenHex = cachedTokenHex else {
            return .success(())
        }
        return await registerHexToken(tokenHex, for: session)
    }

    /// Unregisters the device push token BEFORE the caller clears Keychain auth session.
    /// Persists `pendingCleanupToken` on network failure so cleanup can be retried reliably.
    @discardableResult
    public func cleanupBeforeSignOut(session: StoredAuthSession?) async -> Result<Void, AppError> {
        var meta = await metadataStore.read()
        let tokenToDelete = meta.lastRegisteredToken ?? meta.pendingCleanupToken
        guard let tokenToDelete, !tokenToDelete.isEmpty else {
            updateRegistered(false, pendingCleanup: false, error: nil)
            return .success(())
        }
        guard let session, !session.isExpired(nowEpochSec: clock()) else {
            meta.lastRegisteredUserID = nil
            meta.lastRegisteredToken = nil
            meta.pendingCleanupToken = tokenToDelete
            await metadataStore.write(meta)
            updateRegistered(false, pendingCleanup: true, error: nil)
            return .success(())
        }
        let outcome = await remote.unregisterPushToken(
            accessToken: session.accessToken,
            provider: .apns,
            token: tokenToDelete
        )
        meta.lastRegisteredUserID = nil
        meta.lastRegisteredToken = nil
        switch outcome {
        case .success:
            meta.pendingCleanupToken = nil
            await metadataStore.write(meta)
            updateRegistered(false, pendingCleanup: false, error: nil)
            return .success(())
        case .failure(let error):
            meta.pendingCleanupToken = tokenToDelete
            await metadataStore.write(meta)
            updateRegistered(false, pendingCleanup: true, error: error)
            return .failure(error)
        }
    }

    private func registerHexToken(_ tokenHex: String, for session: StoredAuthSession) async -> Result<Void, AppError> {
        guard !session.isExpired(nowEpochSec: clock()) else {
            updateRegistered(false, pendingCleanup: snapshot.hasPendingCleanup, error: nil)
            return .success(())
        }
        var meta = await metadataStore.read()
        let raw = await centerClient.currentAuthorizationStatus()
        let effective = resolveEffectivePermission(raw: raw, requestedOnce: meta.permissionRequestedOnce)
        guard effective == .granted else {
            updateRegistered(false, pendingCleanup: meta.pendingCleanupToken != nil, error: nil)
            return .success(())
        }
        let unchanged = meta.lastRegisteredUserID == session.userID
            && meta.lastRegisteredToken == tokenHex
            && meta.lastRegisteredAppVersion == appVersion
            && meta.pendingCleanupToken == nil
        if unchanged {
            updateRegistered(true, pendingCleanup: false, error: nil)
            return .success(())
        }
        let request = PushTokenRegistrationRequest(
            platform: .ios,
            provider: .apns,
            environment: pushEnvironment,
            token: tokenHex,
            deviceIDHash: PushTokenSecurity.sha256Hex(meta.installationID),
            appVersion: appVersion
        )
        let result = await remote.registerPushToken(accessToken: session.accessToken, request: request)
        switch result {
        case .success:
            meta.lastRegisteredUserID = session.userID
            meta.lastRegisteredToken = tokenHex
            meta.lastRegisteredAppVersion = appVersion
            meta.pendingCleanupToken = nil
            await metadataStore.write(meta)
            updateRegistered(true, pendingCleanup: false, error: nil)
            return .success(())
        case .failure(let error):
            updateRegistered(false, pendingCleanup: meta.pendingCleanupToken != nil, error: error)
            return .failure(error)
        }
    }

    private func updateRegistered(_ isRegistered: Bool, pendingCleanup: Bool, error: AppError?) {
        snapshot = PushLifecycleSnapshot(
            permissionStatus: snapshot.permissionStatus,
            shouldPromptPermission: snapshot.shouldPromptPermission,
            providerAvailable: centerClient.isAPNsAvailable,
            isRegisteredForActiveSession: isRegistered,
            hasPendingCleanup: pendingCleanup,
            lastError: error
        )
    }

    private func resolveEffectivePermission(raw: PushPermissionStatus, requestedOnce: Bool) -> PushPermissionStatus {
        if !centerClient.isAPNsAvailable { return .unavailable }
        if raw == .granted { return .granted }
        if raw == .denied || requestedOnce { return .denied }
        return .notDetermined
    }
}
