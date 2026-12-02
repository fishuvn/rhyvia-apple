import CryptoKit
import Foundation

public enum NotificationEventType: String, CaseIterable, Codable, Equatable, Sendable {
    case forumReply = "forum_reply"
    case forumMention = "forum_mention"
    case venueRequestApproved = "venue_request_approved"
    case venueRequestRejected = "venue_request_rejected"
    case problemReportUpdated = "problem_report_updated"
    case accountSecurity = "account_security"

    public var label: String {
        switch self {
        case .forumReply: "Forum reply"
        case .forumMention: "Forum mention"
        case .venueRequestApproved: "Venue approved"
        case .venueRequestRejected: "Venue reviewed"
        case .problemReportUpdated: "Report updated"
        case .accountSecurity: "Account security"
        }
    }

    public var channel: NotificationChannel {
        switch self {
        case .accountSecurity: .security
        case .forumReply, .forumMention: .forum
        case .venueRequestApproved, .venueRequestRejected, .problemReportUpdated: .venues
        }
    }
}

public enum NotificationChannel: String, CaseIterable, Equatable, Sendable {
    case forum
    case venues
    case security
}

public struct NotificationItem: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let recipientID: String
    public let actorID: String?
    public let type: NotificationEventType
    public let title: String
    public let body: String
    public let deepLinkPath: String
    public let entityType: String?
    public let entityID: String?
    public let dedupeKey: String?
    public let readAt: String?
    public let createdAt: String

    public var isUnread: Bool {
        guard let readAt else { return true }
        return readAt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    enum CodingKeys: String, CodingKey {
        case id
        case recipientID = "recipient_id"
        case actorID = "actor_id"
        case type
        case title
        case body
        case deepLinkPath = "deep_link_path"
        case entityType = "entity_type"
        case entityID = "entity_id"
        case dedupeKey = "dedupe_key"
        case readAt = "read_at"
        case createdAt = "created_at"
    }

    public init(
        id: String,
        recipientID: String,
        actorID: String? = nil,
        type: NotificationEventType,
        title: String,
        body: String,
        deepLinkPath: String,
        entityType: String? = nil,
        entityID: String? = nil,
        dedupeKey: String? = nil,
        readAt: String? = nil,
        createdAt: String
    ) {
        self.id = id
        self.recipientID = recipientID
        self.actorID = actorID
        self.type = type
        self.title = title
        self.body = body
        self.deepLinkPath = deepLinkPath
        self.entityType = entityType
        self.entityID = entityID
        self.dedupeKey = dedupeKey
        self.readAt = readAt
        self.createdAt = createdAt
    }

    public func markedRead(at timestamp: String) -> NotificationItem {
        NotificationItem(
            id: id,
            recipientID: recipientID,
            actorID: actorID,
            type: type,
            title: title,
            body: body,
            deepLinkPath: deepLinkPath,
            entityType: entityType,
            entityID: entityID,
            dedupeKey: dedupeKey,
            readAt: timestamp,
            createdAt: createdAt
        )
    }
}

/// Exact verified columns of `public.notification_preferences`.
/// `account_security` notifications are server-enforced mandatory and have no opt-out toggle.
public struct NotificationPreferences: Codable, Equatable, Sendable {
    public let userID: String
    public var pushEnabled: Bool
    public var forumReplies: Bool
    public var forumMentions: Bool
    public var venueUpdates: Bool
    public var reportUpdates: Bool
    public let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case pushEnabled = "push_enabled"
        case forumReplies = "forum_replies"
        case forumMentions = "forum_mentions"
        case venueUpdates = "venue_updates"
        case reportUpdates = "report_updates"
        case updatedAt = "updated_at"
    }

    public init(
        userID: String,
        pushEnabled: Bool = true,
        forumReplies: Bool = true,
        forumMentions: Bool = true,
        venueUpdates: Bool = true,
        reportUpdates: Bool = true,
        updatedAt: String? = nil
    ) {
        self.userID = userID
        self.pushEnabled = pushEnabled
        self.forumReplies = forumReplies
        self.forumMentions = forumMentions
        self.venueUpdates = venueUpdates
        self.reportUpdates = reportUpdates
        self.updatedAt = updatedAt
    }
}

public enum PushPlatform: String, Codable, Equatable, Sendable {
    case android
    case ios
}

public enum PushProvider: String, Codable, Equatable, Sendable {
    case fcm
    case apns
}

public enum PushEnvironment: String, Codable, Equatable, Sendable {
    case sandbox
    case production

    /// Apple `aps-environment` entitlement string (`"development"` or `"production"`).
    /// Apple rejects `"sandbox"` as an entitlement value.
    public var appleEntitlementValue: String {
        switch self {
        case .sandbox: "development"
        case .production: "production"
        }
    }

    /// Resolves the logical backend push environment (`"sandbox"` / `"production"`) from
    /// an explicit `Info.plist` / build configuration value before falling back.
    public static func resolve(
        configuredValue: String?,
        fallback: PushEnvironment
    ) -> PushEnvironment {
        guard let raw = configuredValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !raw.isEmpty,
              !raw.hasPrefix("$(") else {
            return fallback
        }
        switch raw {
        case "sandbox", "development", "dev", "staging":
            return .sandbox
        case "production", "prod", "release":
            return .production
        default:
            return fallback
        }
    }
}

public enum PushPermissionStatus: Equatable, Sendable {
    case notDetermined
    case granted
    case denied
    case unavailable
}

public struct PushTokenRegistrationRequest: Equatable, Sendable {
    public let platform: PushPlatform
    public let provider: PushProvider
    public let environment: PushEnvironment
    public let token: String
    public let deviceIDHash: String
    public let appVersion: String

    public init(
        platform: PushPlatform,
        provider: PushProvider,
        environment: PushEnvironment,
        token: String,
        deviceIDHash: String,
        appVersion: String
    ) {
        self.platform = platform
        self.provider = provider
        self.environment = environment
        self.token = token
        self.deviceIDHash = deviceIDHash
        self.appVersion = appVersion
    }

    public func validate() -> String? {
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanHash = deviceIDHash.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanVersion = appVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        let validPairing = (platform == .android && provider == .fcm)
            || (platform == .ios && provider == .apns)
        if !validPairing {
            return "Push platform and provider pairing is invalid."
        }
        if !(32...4096).contains(cleanToken.count) {
            return "Push token length must be between 32 and 4096 characters."
        }
        if !(16...128).contains(cleanHash.count) {
            return "Device identifier hash must be between 16 and 128 characters."
        }
        if !(1...32).contains(cleanVersion.count) {
            return "App version must be between 1 and 32 characters."
        }
        return nil
    }
}

public enum PushTokenSecurity {
    /// Formats raw APNs device token bytes as lowercase hexadecimal string.
    public static func formatAPNsDeviceToken(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    /// Computes lowercase SHA-256 hex of an app-scoped installation identifier.
    /// Never pass hardware identifiers (IDFV / UDID / MAC).
    public static func sha256Hex(_ rawInstallationID: String) -> String {
        let digest = SHA256.hash(data: Data(rawInstallationID.trimmingCharacters(in: .whitespacesAndNewlines).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Redacts a push token for diagnostic strings so raw tokens are never logged.
    public static func redactTokenForLogs(_ token: String?) -> String {
        guard let token, !token.isEmpty else { return "<none>" }
        return "<redacted:\(token.count)ch>"
    }
}
