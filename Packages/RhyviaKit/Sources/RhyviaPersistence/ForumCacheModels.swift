import Foundation
import SwiftData
import RhyviaCore

@Model
public final class CachedForumThread {
    @Attribute(.unique) public var id: String
    public var categoryID: String
    public var title: String
    public var payloadJSON: String
    public var lastAccessedAt: Date
    public var fetchedAt: Date
    @Relationship(deleteRule: .cascade, inverse: \CachedForumPost.thread)
    public var posts: [CachedForumPost] = []

    public init(
        id: String,
        categoryID: String,
        title: String,
        payloadJSON: String,
        lastAccessedAt: Date = Date(),
        fetchedAt: Date = Date(),
        posts: [CachedForumPost] = []
    ) {
        self.id = id
        self.categoryID = categoryID
        self.title = title
        self.payloadJSON = payloadJSON
        self.lastAccessedAt = lastAccessedAt
        self.fetchedAt = fetchedAt
        self.posts = posts
    }
}

@Model
public final class CachedForumPost {
    @Attribute(.unique) public var id: String
    public var threadID: String
    public var createdAt: String
    public var payloadJSON: String
    public var thread: CachedForumThread?

    public init(
        id: String,
        threadID: String,
        createdAt: String,
        payloadJSON: String,
        thread: CachedForumThread? = nil
    ) {
        self.id = id
        self.threadID = threadID
        self.createdAt = createdAt
        self.payloadJSON = payloadJSON
        self.thread = thread
    }
}

public struct CachedForumListSnapshot: Equatable, Sendable {
    public let threads: [ForumThreadSummary]
    public let fetchedAt: Date?
    public let isStale: Bool

    public init(threads: [ForumThreadSummary], fetchedAt: Date?, isStale: Bool) {
        self.threads = threads
        self.fetchedAt = fetchedAt
        self.isStale = isStale
    }
}

public struct CachedForumThreadSnapshot: Equatable, Sendable {
    public let thread: ForumThreadSummary
    public let posts: [ForumPostItem]
    public let fetchedAt: Date
    public let isStale: Bool

    public init(thread: ForumThreadSummary, posts: [ForumPostItem], fetchedAt: Date, isStale: Bool) {
        self.thread = thread
        self.posts = posts
        self.fetchedAt = fetchedAt
        self.isStale = isStale
    }
}

public protocol ForumCacheProtocol: Sendable {
    func saveThreads(_ threads: [ForumThreadSummary], fetchedAt: Date) async throws
    func readCachedThreads(categoryID: String?, searchQuery: String, now: Date) async -> CachedForumListSnapshot
    func saveThreadDetail(_ thread: ForumThreadSummary, posts: [ForumPostItem], fetchedAt: Date) async throws
    func readThreadDetail(threadID: String, now: Date) async -> CachedForumThreadSnapshot?
    func saveAccountProfile(_ profile: UserProfile, cachedAt: Date) async throws
    func readAccountProfile(userID: String) async -> UserProfile?
    func wipeAccountScopedData() async throws
}
