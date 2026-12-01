import Foundation

public struct ForumCategory: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let slug: String
    public let name: String
    public let description: String
    public let sortOrder: Int

    enum CodingKeys: String, CodingKey {
        case id, slug, name, description
        case sortOrder = "sort_order"
    }

    public init(id: String, slug: String, name: String, description: String = "", sortOrder: Int = 0) {
        self.id = id
        self.slug = slug
        self.name = name
        self.description = description
        self.sortOrder = sortOrder
    }
}

public enum CanonicalForumCategories {
    public static let defaultCategories: [ForumCategory] = [
        ForumCategory(
            id: "00000000-0000-4000-8000-000000000001",
            slug: "general",
            name: "General Discussion",
            description: "Rhythm-game news, personal milestones, and community conversation.",
            sortOrder: 1
        ),
        ForumCategory(
            id: "00000000-0000-4000-8000-000000000002",
            slug: "arcade-hunting",
            name: "Arcade Hunting & Travel",
            description: "Finding cabinets while traveling, regional tips, and recommendations.",
            sortOrder: 2
        ),
        ForumCategory(
            id: "00000000-0000-4000-8000-000000000003",
            slug: "hardware-tech",
            name: "Hardware & Maintenance",
            description: "Buttons, touch rings, sensors, card notes, and cabinet care.",
            sortOrder: 3
        ),
        ForumCategory(
            id: "00000000-0000-4000-8000-000000000004",
            slug: "events-meetups",
            name: "Events & Meetups",
            description: "Local tournaments, casual arcade sessions, and meetups.",
            sortOrder: 4
        ),
        ForumCategory(
            id: "00000000-0000-4000-8000-000000000005",
            slug: "site-feedback",
            name: "Site Feedback",
            description: "Bug reports, map data suggestions, and feature ideas for RHYVIA.",
            sortOrder: 5
        )
    ]
}

public struct ForumAuthorSummary: Codable, Equatable, Sendable {
    public let id: String?
    public let username: String
    public let displayName: String?
    public let role: String

    enum CodingKeys: String, CodingKey {
        case id, username, role
        case displayName = "display_name"
    }

    public init(
        id: String? = nil,
        username: String = "deleted-user",
        displayName: String? = nil,
        role: String = "user"
    ) {
        self.id = id
        self.username = username
        self.displayName = displayName
        self.role = role
    }

    public var displayLabel: String {
        if let displayName, !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return displayName
        }
        return username
    }

    public static let deleted = ForumAuthorSummary(
        id: nil,
        username: "deleted-user",
        displayName: "Deleted User",
        role: "user"
    )
}

public enum ForumSortOption: String, CaseIterable, Identifiable, Sendable {
    case latest
    case newest
    case mostDiscussed

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .latest: "Latest Activity"
        case .newest: "Newest"
        case .mostDiscussed: "Most Replies"
        }
    }

    public var orderClause: String {
        switch self {
        case .latest: "is_pinned.desc,last_activity_at.desc"
        case .newest: "is_pinned.desc,created_at.desc"
        case .mostDiscussed: "is_pinned.desc,reply_count.desc,last_activity_at.desc"
        }
    }
}

public struct ForumThreadSummary: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let categoryID: String
    public let venueID: String?
    public let gameID: String?
    public let authorID: String?
    public let title: String
    public let body: String
    public let isPinned: Bool
    public let isLocked: Bool
    public let isHidden: Bool
    public let replyCount: Int
    public let lastActivityAt: String
    public let createdAt: String
    public let updatedAt: String?
    public let author: ForumAuthorSummary
    public let categoryName: String?

    public init(
        id: String,
        categoryID: String,
        venueID: String? = nil,
        gameID: String? = nil,
        authorID: String? = nil,
        title: String,
        body: String,
        isPinned: Bool = false,
        isLocked: Bool = false,
        isHidden: Bool = false,
        replyCount: Int = 0,
        lastActivityAt: String,
        createdAt: String,
        updatedAt: String? = nil,
        author: ForumAuthorSummary = .deleted,
        categoryName: String? = nil
    ) {
        self.id = id
        self.categoryID = categoryID
        self.venueID = venueID
        self.gameID = gameID
        self.authorID = authorID
        self.title = title
        self.body = body
        self.isPinned = isPinned
        self.isLocked = isLocked
        self.isHidden = isHidden
        self.replyCount = replyCount
        self.lastActivityAt = lastActivityAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.author = author
        self.categoryName = categoryName
    }

    public var bodyExcerpt: String {
        let collapsed = body.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if collapsed.count <= 160 { return collapsed }
        return String(collapsed.prefix(159)).trimmingCharacters(in: .whitespaces) + "…"
    }
}

public struct ForumPostItem: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let threadID: String
    public let parentID: String?
    public let authorID: String?
    public let body: String
    public let isHidden: Bool
    public let createdAt: String
    public let updatedAt: String?
    public let author: ForumAuthorSummary

    public init(
        id: String,
        threadID: String,
        parentID: String? = nil,
        authorID: String? = nil,
        body: String,
        isHidden: Bool = false,
        createdAt: String,
        updatedAt: String? = nil,
        author: ForumAuthorSummary = .deleted
    ) {
        self.id = id
        self.threadID = threadID
        self.parentID = parentID
        self.authorID = authorID
        self.body = body
        self.isHidden = isHidden
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.author = author
    }
}

public struct ForumThreadDraft: Equatable, Sendable {
    public var categoryID: String
    public var title: String
    public var body: String
    public var venueID: String?
    public var gameID: String?
    public let clientRequestID: String

    public init(
        categoryID: String,
        title: String = "",
        body: String = "",
        venueID: String? = nil,
        gameID: String? = nil,
        clientRequestID: String = UUID().uuidString.lowercased()
    ) {
        self.categoryID = categoryID
        self.title = title
        self.body = body
        self.venueID = venueID
        self.gameID = gameID
        self.clientRequestID = clientRequestID
    }

    public func validate() -> String? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if !UUIDValidator.isValid(categoryID) { return "Select a valid forum category." }
        if !UUIDValidator.isValid(clientRequestID) { return "Invalid idempotency key." }
        if let venueID, !UUIDValidator.isValid(venueID) { return "Invalid venue reference." }
        if let gameID, !UUIDValidator.isValid(gameID) { return "Invalid game reference." }
        if !(3...180).contains(cleanTitle.count) { return "Thread title must be between 3 and 180 characters." }
        if !(5...10_000).contains(cleanBody.count) { return "Thread body must be between 5 and 10,000 characters." }
        return nil
    }
}

public struct ForumReplyDraft: Equatable, Sendable {
    public let threadID: String
    public var parentID: String?
    public var body: String
    public let clientRequestID: String

    public init(
        threadID: String,
        parentID: String? = nil,
        body: String = "",
        clientRequestID: String = UUID().uuidString.lowercased()
    ) {
        self.threadID = threadID
        self.parentID = parentID
        self.body = body
        self.clientRequestID = clientRequestID
    }

    public func validate() -> String? {
        let cleanBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if !UUIDValidator.isValid(threadID) { return "Invalid thread reference." }
        if let parentID, !UUIDValidator.isValid(parentID) { return "Invalid parent post reference." }
        if !UUIDValidator.isValid(clientRequestID) { return "Invalid idempotency key." }
        if !(1...6_000).contains(cleanBody.count) { return "Reply body must be between 1 and 6,000 characters." }
        return nil
    }
}

public enum ForumSearchQuerySanitizer {
    public static func escapeIlike(_ raw: String) -> String {
        let stripped = raw.replacingOccurrences(of: "*", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let truncated = String(stripped.prefix(100))
        return truncated
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }
}
