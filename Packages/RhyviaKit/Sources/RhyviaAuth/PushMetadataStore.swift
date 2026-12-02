import Foundation
import RhyviaCore
import Security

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
