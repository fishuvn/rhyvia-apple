import Foundation
import Observation
import RhyviaAuth
import RhyviaCore
import RhyviaNetworking
import RhyviaPersistence

@MainActor
@Observable
public final class ForumStore {
    public private(set) var activeUserID: String?
    public private(set) var categories: [ForumCategory] = CanonicalForumCategories.defaultCategories
    public private(set) var selectedCategoryID: String?
    public var searchQuery: String = ""
    public private(set) var sort: ForumSortOption = .latest
    public private(set) var threads: [ForumThreadSummary] = []
    public private(set) var isLoadingThreads: Bool = false
    public private(set) var isLoadingMoreThreads: Bool = false
    public private(set) var hasMoreThreads: Bool = false
    public private(set) var staleBanner: String?
    public private(set) var error: AppError?
    public private(set) var activeDetail: ForumThreadDetailState?
    public var threadDraft: ForumThreadDraft?
    public private(set) var threadWriteState: ForumWriteState<ForumThreadSummary> = .idle
    public var replyDraft: ForumReplyDraft?
    public private(set) var replyWriteState: ForumWriteState<ForumPostItem> = .idle

    private let remote: any ForumRemoteDataSource
    private let cache: (any ForumCacheProtocol)?
    private let pageSize: Int
    private let postPageSize: Int
    private let clock: @Sendable () -> Date

    public init(
        remote: any ForumRemoteDataSource,
        cache: (any ForumCacheProtocol)? = nil,
        pageSize: Int = 20,
        postPageSize: Int = 50,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.remote = remote
        self.cache = cache
        self.pageSize = pageSize
        self.postPageSize = postPageSize
        self.clock = clock
    }

    public func syncSession(_ session: StoredAuthSession?) {
        let validUID = validSession(session)?.userID
        if let prevUID = activeUserID, validUID != prevUID {
            activeUserID = validUID
            threadDraft = nil
            threadWriteState = .idle
            replyDraft = nil
            replyWriteState = .idle
        } else if activeUserID == nil, let validUID {
            activeUserID = validUID
        }
    }

    public func loadCategories() async {
        if case .success(let loaded) = await remote.fetchCategories() {
            categories = loaded
        }
    }

    public func loadThreads(
        session: StoredAuthSession? = nil,
        categoryID: String? = nil,
        keepCategory: Bool = true,
        searchQuery: String? = nil,
        sort: ForumSortOption? = nil
    ) async {
        syncSession(session)
        if !keepCategory { selectedCategoryID = categoryID }
        if let searchQuery { self.searchQuery = searchQuery }
        if let sort { self.sort = sort }
        isLoadingThreads = true
        error = nil
        let query = ForumThreadQuery(
            categoryID: selectedCategoryID,
            searchQuery: self.searchQuery,
            sort: self.sort,
            limit: pageSize,
            offset: 0
        )
        let res = await remote.fetchThreads(query: query, accessToken: validSession(session)?.accessToken)
        switch res {
        case .success(let rows):
            try? await cache?.saveThreads(rows, fetchedAt: clock())
            threads = rows
            isLoadingThreads = false
            hasMoreThreads = rows.count >= pageSize
            staleBanner = nil
            error = nil
        case .failure(let appError):
            let cached = await cache?.readCachedThreads(
                categoryID: selectedCategoryID,
                searchQuery: self.searchQuery,
                now: clock()
            )
            let fallback = (cached?.threads.isEmpty == false ? cached?.threads : nil) ?? threads
            threads = fallback
            isLoadingThreads = false
            hasMoreThreads = false
            staleBanner = fallback.isEmpty ? nil : "Offline · showing cached discussions"
            error = fallback.isEmpty ? appError : nil
        }
    }

    public func loadMoreThreads(session: StoredAuthSession? = nil) async {
        guard !isLoadingThreads, !isLoadingMoreThreads, hasMoreThreads else { return }
        isLoadingMoreThreads = true
        error = nil
        let query = ForumThreadQuery(
            categoryID: selectedCategoryID,
            searchQuery: searchQuery,
            sort: sort,
            limit: pageSize,
            offset: threads.count
        )
        let res = await remote.fetchThreads(query: query, accessToken: validSession(session)?.accessToken)
        switch res {
        case .success(let rows):
            let seen = Set(threads.map(\.id))
            threads.append(contentsOf: rows.filter { !seen.contains($0.id) })
            isLoadingMoreThreads = false
            hasMoreThreads = rows.count >= pageSize
        case .failure(let appError):
            isLoadingMoreThreads = false
            error = appError
        }
    }

    public func openThread(
        threadID: String,
        targetPostID: String? = nil,
        session: StoredAuthSession? = nil
    ) async {
        syncSession(session)
        guard UUIDValidator.isValid(threadID) else {
            activeDetail = ForumThreadDetailState(
                threadID: threadID,
                error: AppError(code: .validationError, message: "Invalid forum link.", retryable: false)
            )
            return
        }
        let cleanTarget = targetPostID.flatMap { UUIDValidator.isValid($0) ? $0 : nil }
        activeDetail = ForumThreadDetailState(threadID: threadID, isLoading: true, targetPostID: cleanTarget)
        replyDraft = ForumReplyDraft(threadID: threadID)
        replyWriteState = .idle
        let token = validSession(session)?.accessToken
        let threadRes = await remote.fetchThreadByID(threadID, accessToken: token)
        switch threadRes {
        case .failure(let appError):
            await applyCachedThreadFallback(threadID: threadID, targetPostID: cleanTarget, error: appError)
        case .success(let thread):
            let postsRes = await remote.fetchThreadPosts(
                threadID: threadID,
                limit: postPageSize,
                offset: 0,
                accessToken: token
            )
            let posts = (try? postsRes.get()) ?? []
            try? await cache?.saveThreadDetail(thread, posts: posts, fetchedAt: clock())
            let hasMore = posts.count >= postPageSize
            let target = resolveTargetPost(posts: posts, targetPostID: cleanTarget, hasMore: hasMore)
            activeDetail = ForumThreadDetailState(
                threadID: threadID,
                thread: thread,
                posts: posts,
                isLoading: false,
                hasMorePosts: hasMore,
                error: postsRes.failureError,
                targetPostID: cleanTarget,
                highlightedPostID: target.highlighted,
                targetPostUnavailableBanner: target.banner
            )
        }
    }

    public func loadMorePosts(session: StoredAuthSession? = nil) async {
        guard var detail = activeDetail, !detail.isLoading, !detail.isLoadingMorePosts, detail.hasMorePosts else {
            return
        }
        detail.isLoadingMorePosts = true
        detail.error = nil
        activeDetail = detail
        let res = await remote.fetchThreadPosts(
            threadID: detail.threadID,
            limit: postPageSize,
            offset: detail.posts.count,
            accessToken: validSession(session)?.accessToken
        )
        switch res {
        case .success(let rows):
            let seen = Set(detail.posts.map(\.id))
            detail.posts.append(contentsOf: rows.filter { !seen.contains($0.id) })
            detail.isLoadingMorePosts = false
            detail.hasMorePosts = rows.count >= postPageSize
            let target = resolveTargetPost(
                posts: detail.posts,
                targetPostID: detail.targetPostID,
                hasMore: detail.hasMorePosts
            )
            detail.highlightedPostID = target.highlighted
            detail.targetPostUnavailableBanner = target.banner
            if let thread = detail.thread {
                try? await cache?.saveThreadDetail(thread, posts: detail.posts, fetchedAt: clock())
            }
            activeDetail = detail
        case .failure(let appError):
            detail.isLoadingMorePosts = false
            detail.error = appError
            activeDetail = detail
        }
    }

    public func clearTargetPostHighlight() {
        activeDetail?.highlightedPostID = nil
    }

    public func closeThreadDetail() {
        activeDetail = nil
        replyDraft = nil
        replyWriteState = .idle
    }

    public func startThreadDraft(categoryID: String) {
        threadDraft = ForumThreadDraft(categoryID: categoryID)
        threadWriteState = .idle
    }
}

public extension ForumStore {
    @discardableResult
    func submitThread(resolveSession: () async -> StoredAuthSession?) async -> Result<ForumThreadSummary?, AppError> {
        await submitThread(session: await resolveSession())
    }

    @discardableResult
    func submitThread(session: StoredAuthSession?) async -> Result<ForumThreadSummary?, AppError> {
        if let valid = validSession(session) { syncSession(valid) }
        guard let draft = threadDraft else {
            return failThread(AppError(code: .validationError, message: "No thread draft active.", retryable: false))
        }
        guard let valid = validSession(session) else {
            return failThread(
                AppError(code: .unauthenticated, message: "Sign in to start a discussion.", retryable: false)
            )
        }
        if let validation = draft.validate() {
            return failThread(AppError(code: .validationError, message: validation, retryable: false))
        }
        if case .submitting = threadWriteState {
            return .failure(AppError(code: .conflict, message: "Thread submission in progress.", retryable: false))
        }
        threadWriteState = .submitting
        let res = await remote.createThread(accessToken: valid.accessToken, authorID: valid.userID, draft: draft)
        switch res {
        case .success(let created):
            threads = [created] + threads.filter { $0.id != created.id }
            threadWriteState = .succeeded(created, idempotentDuplicate: false)
            return .success(created)
        case .failure(let appError):
            if appError.code == .conflict {
                threadWriteState = .succeeded(nil, idempotentDuplicate: true)
                return .success(nil)
            }
            return failThread(appError)
        }
    }

    @discardableResult
    func submitReply(resolveSession: () async -> StoredAuthSession?) async -> Result<ForumPostItem?, AppError> {
        await submitReply(session: await resolveSession())
    }

    @discardableResult
    func submitReply(session: StoredAuthSession?) async -> Result<ForumPostItem?, AppError> {
        if let valid = validSession(session) { syncSession(valid) }
        if let preflightError = validateReplyPreflight(session: session) {
            return failReply(preflightError)
        }
        guard let draft = replyDraft, let valid = validSession(session) else {
            return failReply(AppError(code: .unauthenticated, message: "Sign in to reply.", retryable: false))
        }
        if case .submitting = replyWriteState {
            return .failure(AppError(code: .conflict, message: "Reply submission in progress.", retryable: false))
        }
        replyWriteState = .submitting
        let res = await remote.createReply(accessToken: valid.accessToken, authorID: valid.userID, draft: draft)
        switch res {
        case .success(let post):
            activeDetail?.posts.append(post)
            replyDraft = ForumReplyDraft(threadID: draft.threadID)
            replyWriteState = .succeeded(post, idempotentDuplicate: false)
            return .success(post)
        case .failure(let appError):
            if appError.code == .conflict {
                replyWriteState = .succeeded(nil, idempotentDuplicate: true)
                return .success(nil)
            }
            return failReply(appError)
        }
    }
}

private extension ForumStore {
    func applyCachedThreadFallback(threadID: String, targetPostID: String?, error: AppError) async {
        if error.code != .notFound, let cached = await cache?.readThreadDetail(threadID: threadID, now: clock()) {
            let target = resolveTargetPost(posts: cached.posts, targetPostID: targetPostID, hasMore: false)
            activeDetail = ForumThreadDetailState(
                threadID: threadID,
                thread: cached.thread,
                posts: cached.posts,
                isLoading: false,
                staleBanner: "Offline · showing cached thread",
                targetPostID: targetPostID,
                highlightedPostID: target.highlighted,
                targetPostUnavailableBanner: target.banner
            )
        } else {
            activeDetail = ForumThreadDetailState(
                threadID: threadID,
                isLoading: false,
                error: error,
                targetPostID: targetPostID
            )
        }
    }

    func validateReplyPreflight(session: StoredAuthSession?) -> AppError? {
        guard let detail = activeDetail, let draft = replyDraft else {
            return AppError(code: .validationError, message: "Open a thread before replying.", retryable: false)
        }
        if detail.thread?.isHidden == true {
            return AppError(code: .forbidden, message: "Replies cannot be posted to a hidden thread.", retryable: false)
        }
        if detail.thread?.isLocked == true {
            return AppError(
                code: .forbidden,
                message: "This thread is locked and no longer accepts replies.",
                retryable: false
            )
        }
        guard validSession(session) != nil else {
            return AppError(code: .unauthenticated, message: "Sign in to reply.", retryable: false)
        }
        if let msg = draft.validate() {
            return AppError(code: .validationError, message: msg, retryable: false)
        }
        return nil
    }

    func resolveTargetPost(
        posts: [ForumPostItem],
        targetPostID: String?,
        hasMore: Bool
    ) -> (highlighted: String?, banner: String?) {
        guard let targetPostID else { return (nil, nil) }
        if let matched = posts.first(where: { $0.id == targetPostID }) {
            return matched.isHidden
                ? (nil, "The referenced reply is hidden or unavailable.")
                : (targetPostID, nil)
        }
        return hasMore
            ? (nil, "Referenced reply is on a later page. Tap Load More Replies.")
            : (nil, "The referenced reply could not be found (it may have been removed).")
    }

    func failThread(_ appError: AppError) -> Result<ForumThreadSummary?, AppError> {
        threadWriteState = .failed(appError)
        return .failure(appError)
    }

    func failReply(_ appError: AppError) -> Result<ForumPostItem?, AppError> {
        replyWriteState = .failed(appError)
        return .failure(appError)
    }

    func validSession(_ session: StoredAuthSession?) -> StoredAuthSession? {
        guard let session, !session.isExpired(nowEpochSec: clock().timeIntervalSince1970) else { return nil }
        return session
    }
}

private extension Result {
    var failureError: Failure? {
        if case .failure(let err) = self { return err }
        return nil
    }
}
