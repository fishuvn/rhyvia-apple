import Foundation
import RhyviaCore

struct PublicProfileLookupResult: Sendable {
    let profilesByID: [String: ForumAuthorSummary]
    let succeeded: Bool

    func resolveAuthor(authorID: String?, embedded: ForumAuthorSummary?) -> ForumAuthorSummary {
        guard let rawID = authorID?.trimmingCharacters(in: .whitespacesAndNewlines), !rawID.isEmpty else {
            return embedded ?? .deleted
        }
        let normalizedID = rawID.lowercased()
        if let profile = profilesByID[normalizedID] {
            return profile
        }
        if let embedded {
            return embedded
        }
        if succeeded {
            return .deleted
        }
        return ForumAuthorSummary(
            id: authorID,
            username: "member",
            displayName: "Community Member",
            role: "user"
        )
    }
}

struct PublicProfilesRPCPayload: Encodable, Sendable {
    let userIDs: [String]

    enum CodingKeys: String, CodingKey {
        case userIDs = "p_user_ids"
    }
}

struct PublicProfileRowDTO: Decodable, Sendable {
    let id: String
    let username: String
    let displayName: String?
    let avatarURL: String?

    enum CodingKeys: String, CodingKey {
        case id, username
        case displayName = "display_name"
        case avatarURL = "avatar_url"
    }

    func toAuthorSummary() -> ForumAuthorSummary {
        ForumAuthorSummary(
            id: id,
            username: username,
            displayName: displayName,
            role: "user"
        )
    }
}

struct ForumCategoryRefDTO: Codable, Sendable {
    let id: String
    let slug: String
    let name: String
}

struct ForumThreadRowDTO: Codable, Sendable {
    let id: String
    let categoryID: String
    let venueID: String?
    let gameID: String?
    let authorID: String?
    let title: String
    let body: String
    let isPinned: Bool
    let isLocked: Bool
    let isHidden: Bool
    let replyCount: Int
    let lastActivityAt: String
    let createdAt: String
    let updatedAt: String?
    let profiles: ForumAuthorSummary?
    let category: ForumCategoryRefDTO?

    enum CodingKeys: String, CodingKey {
        case id, title, body, profiles
        case categoryID = "category_id"
        case venueID = "venue_id"
        case gameID = "game_id"
        case authorID = "author_id"
        case isPinned = "is_pinned"
        case isLocked = "is_locked"
        case isHidden = "is_hidden"
        case replyCount = "reply_count"
        case lastActivityAt = "last_activity_at"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case category = "forum_categories"
    }

    func toDomain(lookup: PublicProfileLookupResult) -> ForumThreadSummary {
        ForumThreadSummary(
            id: id,
            categoryID: categoryID,
            venueID: venueID,
            gameID: gameID,
            authorID: authorID,
            title: title,
            body: body,
            isPinned: isPinned,
            isLocked: isLocked,
            isHidden: isHidden,
            replyCount: replyCount,
            lastActivityAt: lastActivityAt,
            createdAt: createdAt,
            updatedAt: updatedAt,
            author: lookup.resolveAuthor(authorID: authorID, embedded: profiles),
            categoryName: category?.name
        )
    }
}

struct ForumPostRowDTO: Codable, Sendable {
    let id: String
    let threadID: String
    let parentID: String?
    let authorID: String?
    let body: String
    let isHidden: Bool
    let createdAt: String
    let updatedAt: String?
    let profiles: ForumAuthorSummary?

    enum CodingKeys: String, CodingKey {
        case id, body, profiles
        case threadID = "thread_id"
        case parentID = "parent_id"
        case authorID = "author_id"
        case isHidden = "is_hidden"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    func toDomain(lookup: PublicProfileLookupResult) -> ForumPostItem {
        ForumPostItem(
            id: id,
            threadID: threadID,
            parentID: parentID,
            authorID: authorID,
            body: body,
            isHidden: isHidden,
            createdAt: createdAt,
            updatedAt: updatedAt,
            author: lookup.resolveAuthor(authorID: authorID, embedded: profiles)
        )
    }
}

struct CreateThreadPayload: Encodable {
    let categoryID: String
    let venueID: String?
    let gameID: String?
    let authorID: String
    let title: String
    let body: String
    let isPinned = false
    let isLocked = false
    let isHidden = false
    let replyCount = 0
    let clientRequestID: String

    enum CodingKeys: String, CodingKey {
        case title, body
        case categoryID = "category_id"
        case venueID = "venue_id"
        case gameID = "game_id"
        case authorID = "author_id"
        case isPinned = "is_pinned"
        case isLocked = "is_locked"
        case isHidden = "is_hidden"
        case replyCount = "reply_count"
        case clientRequestID = "client_request_id"
    }
}

struct CreateReplyPayload: Encodable {
    let threadID: String
    let parentID: String?
    let authorID: String
    let body: String
    let isHidden = false
    let clientRequestID: String

    enum CodingKeys: String, CodingKey {
        case body
        case threadID = "thread_id"
        case parentID = "parent_id"
        case authorID = "author_id"
        case isHidden = "is_hidden"
        case clientRequestID = "client_request_id"
    }
}
