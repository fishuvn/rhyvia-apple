import Foundation
import RhyviaCore

struct ForumCategoryRefDTO: Codable {
    let id: String
    let slug: String
    let name: String
}

struct ForumThreadRowDTO: Codable {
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

    func toDomain() -> ForumThreadSummary {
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
            author: profiles ?? .deleted,
            categoryName: category?.name
        )
    }
}

struct ForumPostRowDTO: Codable {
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

    func toDomain() -> ForumPostItem {
        ForumPostItem(
            id: id,
            threadID: threadID,
            parentID: parentID,
            authorID: authorID,
            body: body,
            isHidden: isHidden,
            createdAt: createdAt,
            updatedAt: updatedAt,
            author: profiles ?? .deleted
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
