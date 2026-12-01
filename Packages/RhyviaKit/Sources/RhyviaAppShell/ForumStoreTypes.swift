import Foundation
import RhyviaCore

public enum ForumWriteState<Record: Equatable & Sendable>: Equatable, Sendable {
    case idle
    case submitting
    case succeeded(Record?, idempotentDuplicate: Bool)
    case failed(AppError)
}

public struct ForumThreadDetailState: Equatable, Sendable {
    public let threadID: String
    public var thread: ForumThreadSummary?
    public var posts: [ForumPostItem]
    public var isLoading: Bool
    public var isLoadingMorePosts: Bool
    public var hasMorePosts: Bool
    public var staleBanner: String?
    public var error: AppError?
    public var targetPostID: String?
    public var highlightedPostID: String?
    public var targetPostUnavailableBanner: String?

    public init(
        threadID: String,
        thread: ForumThreadSummary? = nil,
        posts: [ForumPostItem] = [],
        isLoading: Bool = false,
        isLoadingMorePosts: Bool = false,
        hasMorePosts: Bool = false,
        staleBanner: String? = nil,
        error: AppError? = nil,
        targetPostID: String? = nil,
        highlightedPostID: String? = nil,
        targetPostUnavailableBanner: String? = nil
    ) {
        self.threadID = threadID
        self.thread = thread
        self.posts = posts
        self.isLoading = isLoading
        self.isLoadingMorePosts = isLoadingMorePosts
        self.hasMorePosts = hasMorePosts
        self.staleBanner = staleBanner
        self.error = error
        self.targetPostID = targetPostID
        self.highlightedPostID = highlightedPostID
        self.targetPostUnavailableBanner = targetPostUnavailableBanner
    }
}
