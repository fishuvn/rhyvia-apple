import Foundation

/// Verified `public.profiles` schema (migration 202611290001).
/// Privileged columns (`role`, `is_banned`) are strictly read-only on clients.
public struct UserProfile: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let username: String
    public let displayName: String?
    public let avatarURL: String?
    public let bio: String?
    public let homeCountry: String?
    public let role: String
    public let isBanned: Bool
    public let createdAt: String?
    public let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, username, bio, role
        case displayName = "display_name"
        case avatarURL = "avatar_url"
        case homeCountry = "home_country"
        case isBanned = "is_banned"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(
        id: String,
        username: String,
        displayName: String? = nil,
        avatarURL: String? = nil,
        bio: String? = nil,
        homeCountry: String? = nil,
        role: String = "user",
        isBanned: Bool = false,
        createdAt: String? = nil,
        updatedAt: String? = nil
    ) {
        self.id = id
        self.username = username
        self.displayName = displayName
        self.avatarURL = avatarURL
        self.bio = bio
        self.homeCountry = homeCountry
        self.role = role
        self.isBanned = isBanned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// Permitted editable profile fields matching RLS `profiles_update_own` and `profileUpdateSchema`.
public struct ProfileEditDraft: Equatable, Sendable {
    public var username: String
    public var displayName: String
    public var bio: String
    public var homeCountry: String

    public init(username: String, displayName: String = "", bio: String = "", homeCountry: String = "") {
        self.username = username
        self.displayName = displayName
        self.bio = bio
        self.homeCountry = homeCountry
    }

    public static func fromProfile(_ profile: UserProfile) -> ProfileEditDraft {
        ProfileEditDraft(
            username: profile.username,
            displayName: profile.displayName ?? "",
            bio: profile.bio ?? "",
            homeCountry: (profile.homeCountry ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        )
    }

    public func normalized() -> ProfileEditDraft {
        ProfileEditDraft(
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines),
            bio: bio.trimmingCharacters(in: .whitespacesAndNewlines),
            homeCountry: homeCountry.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        )
    }

    public func validate() -> String? {
        let norm = normalized()
        let validUsername = (3...32).contains(norm.username.count) && norm.username.allSatisfy { char in
            char.isASCII && (char.isLetter || char.isNumber || char == "_" || char == "-")
        }
        if !validUsername {
            return "Username must be 3-32 characters (letters, numbers, _ or -)."
        }
        if norm.displayName.count > 64 {
            return "Display name must be 64 characters or fewer."
        }
        if norm.bio.count > 500 {
            return "Bio must be 500 characters or fewer."
        }
        if !norm.homeCountry.isEmpty {
            let validCountry = norm.homeCountry.count == 2 &&
                norm.homeCountry.allSatisfy { $0.isASCII && $0.isLetter && $0.isUppercase }
            if !validCountry {
                return "Home country must be a 2-letter ISO code (e.g. JP, VN, US)."
            }
        }
        return nil
    }
}

public struct StorageCleanupCounts: Codable, Equatable, Sendable {
    public let venueMedia: Int
    public let reportMedia: Int

    public init(venueMedia: Int = 0, reportMedia: Int = 0) {
        self.venueMedia = venueMedia
        self.reportMedia = reportMedia
    }
}

public struct AccountDeletionResult: Codable, Equatable, Sendable {
    public let deleted: Bool
    public let idempotent: Bool
    public let storageRemoved: StorageCleanupCounts

    public init(
        deleted: Bool = true,
        idempotent: Bool = false,
        storageRemoved: StorageCleanupCounts = StorageCleanupCounts()
    ) {
        self.deleted = deleted
        self.idempotent = idempotent
        self.storageRemoved = storageRemoved
    }
}

public enum AccountDeletionContract {
    public static let confirmationToken = "DELETE"
    public static let edgeFunctionName = "account-delete"

    public static func isConfirmationValid(_ input: String) -> Bool {
        input.trimmingCharacters(in: .whitespacesAndNewlines) == confirmationToken
    }
}
