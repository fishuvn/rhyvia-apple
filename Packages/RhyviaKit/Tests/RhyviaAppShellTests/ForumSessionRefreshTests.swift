import Foundation
import Testing
@testable import RhyviaAppShell
@testable import RhyviaAuth
@testable import RhyviaCore
@testable import RhyviaNetworking

private actor ForumRefreshTokenStore: AuthTokenStore {
    var session: StoredAuthSession?
    var clearCount = 0

    init(session: StoredAuthSession?) {
        self.session = session
    }

    func readSession() async -> StoredAuthSession? { session }
    func writeSession(_ session: StoredAuthSession) async throws { self.session = session }
    func savePendingPKCE(state: String, codeVerifier: String) async throws {}
    func consumePendingPKCE(state: String) async -> String? { nil }

    func clearAll() async {
        session = nil
        clearCount += 1
    }
}

private actor ForumRefreshWiper: AccountCacheWiper {
    func wipeAccountScopedCaches() async {}
}

private actor ScriptedTokenRefresher: AuthTokenRefresher {
    private var nextResult: TokenRefreshResult
    private(set) var refreshCalls = 0

    init(initial: TokenRefreshResult) {
        self.nextResult = initial
    }

    func setNextResult(_ result: TokenRefreshResult) {
        nextResult = result
    }

    func refresh(refreshToken: String) async throws -> StoredAuthSession? {
        if case .refreshed(let session) = await refreshDetailed(refreshToken: refreshToken) {
            return session
        }
        return nil
    }

    func refreshDetailed(refreshToken: String) async -> TokenRefreshResult {
        refreshCalls += 1
        return nextResult
    }
}

private actor TokenCapturingForumRemote: ForumRemoteDataSource {
    private(set) var threadTokens: [String] = []
    private(set) var replyTokens: [String] = []
    private let thread: ForumThreadSummary

    init(thread: ForumThreadSummary) {
        self.thread = thread
    }

    func fetchCategories() async -> Result<[ForumCategory], AppError> {
        .success(CanonicalForumCategories.defaultCategories)
    }

    func fetchThreads(query: ForumThreadQuery, accessToken: String?) async -> Result<[ForumThreadSummary], AppError> {
        .success([thread])
    }

    func fetchThreadByID(_ threadID: String, accessToken: String?) async -> Result<ForumThreadSummary, AppError> {
        .success(thread)
    }

    func fetchThreadPosts(
        threadID: String,
        limit: Int,
        offset: Int,
        accessToken: String?
    ) async -> Result<[ForumPostItem], AppError> { .success([]) }

    func createThread(
        accessToken: String,
        authorID: String,
        draft: ForumThreadDraft
    ) async -> Result<ForumThreadSummary, AppError> {
        threadTokens.append(accessToken)
        return .success(
            ForumThreadSummary(
                id: "99999999-9999-4999-8999-999999999999",
                categoryID: draft.categoryID,
                title: draft.title,
                body: draft.body,
                lastActivityAt: "2026-12-10T00:00:00Z",
                createdAt: "2026-12-10T00:00:00Z"
            )
        )
    }

    func createReply(
        accessToken: String,
        authorID: String,
        draft: ForumReplyDraft
    ) async -> Result<ForumPostItem, AppError> {
        replyTokens.append(accessToken)
        return .success(
            ForumPostItem(
                id: "88888888-8888-4888-8888-888888888888",
                threadID: draft.threadID,
                body: draft.body,
                createdAt: "2026-12-10T00:01:00Z"
            )
        )
    }
}

@Suite("Forum Writes Refresh Expired Sessions & Preserve Drafts on Transient Failure")
@MainActor
struct ForumSessionRefreshTests {
    private let threadID = "33333333-3333-4333-8333-333333333333"
    private let categoryID = "44444444-4444-4444-8444-444444444444"
    private let initialSession = StoredAuthSession(
        userID: "11111111-1111-4111-8111-111111111111",
        accessToken: "jwt-initial",
        refreshToken: "rt-1",
        expiresAtEpochSec: 1_500
    )
    private let refreshedSession = StoredAuthSession(
        userID: "11111111-1111-4111-8111-111111111111",
        accessToken: "jwt-refreshed",
        refreshToken: "rt-2",
        expiresAtEpochSec: 9_000
    )

    private func makeThread() -> ForumThreadSummary {
        ForumThreadSummary(
            id: threadID,
            categoryID: categoryID,
            title: "Cabinet maintenance",
            body: "Initial post",
            lastActivityAt: "2026-12-10T00:00:00Z",
            createdAt: "2026-12-10T00:00:00Z"
        )
    }

    @Test("Refreshes expired session at action boundary before submitting thread and reply")
    func refreshesExpiredSessionBeforeThreadAndReplyWrites() async throws {
        let tokenStore = ForumRefreshTokenStore(session: initialSession)
        let refresher = ScriptedTokenRefresher(initial: .refreshed(refreshedSession))
        let coordinator = AuthSessionCoordinator(
            tokenStore: tokenStore,
            refresher: refresher,
            cacheWiper: ForumRefreshWiper(),
            clock: { 2_000 }
        )
        try await coordinator.onSessionEstablished(initialSession)

        let remote = TokenCapturingForumRemote(thread: makeThread())
        let store = ForumStore(remote: remote, clock: { Date(timeIntervalSince1970: 2_000) })
        await store.openThread(threadID: threadID, session: refreshedSession)

        store.startThreadDraft(categoryID: categoryID)
        store.threadDraft?.title = "Refresh test thread"
        store.threadDraft?.body = "Posted after silent refresh"
        let threadRes = await store.submitThread { await coordinator.ensureValidSession() }
        if case .failure(let err) = threadRes {
            Issue.record("Expected thread submission to succeed after refresh, got \(err)")
        }

        store.replyDraft?.body = "Reply after silent refresh"
        let replyRes = await store.submitReply { await coordinator.ensureValidSession() }
        if case .failure(let err) = replyRes {
            Issue.record("Expected reply submission to succeed after refresh, got \(err)")
        }

        #expect(await refresher.refreshCalls == 1)
        #expect(await remote.threadTokens == ["jwt-refreshed"])
        #expect(await remote.replyTokens == ["jwt-refreshed"])
    }

    @Test("Transient refresh failure preserves thread and reply drafts and allows retry once online")
    func transientRefreshFailurePreservesDraftsForRetry() async throws {
        let tokenStore = ForumRefreshTokenStore(session: initialSession)
        let refresher = ScriptedTokenRefresher(initial: .transientOrAmbiguousFailure("HTTP 503"))
        let coordinator = AuthSessionCoordinator(
            tokenStore: tokenStore,
            refresher: refresher,
            cacheWiper: ForumRefreshWiper(),
            clock: { 2_000 }
        )
        try await coordinator.onSessionEstablished(initialSession)

        let remote = TokenCapturingForumRemote(thread: makeThread())
        let store = ForumStore(remote: remote, clock: { Date(timeIntervalSince1970: 2_000) })
        await store.openThread(threadID: threadID, session: refreshedSession)

        store.startThreadDraft(categoryID: categoryID)
        store.threadDraft?.title = "Draft survives offline refresh"
        store.threadDraft?.body = "Keep this thread body intact"
        let threadKey = try #require(store.threadDraft?.clientRequestID)

        store.replyDraft?.body = "Keep this reply body intact"
        let replyKey = try #require(store.replyDraft?.clientRequestID)

        let failedThread = await store.submitThread { await coordinator.ensureValidSession() }
        let failedReply = await store.submitReply { await coordinator.ensureValidSession() }
        if case .success = failedThread { Issue.record("Expected unauthenticated failure on transient refresh error") }
        if case .success = failedReply { Issue.record("Expected unauthenticated failure on transient refresh error") }

        #expect(store.threadDraft?.title == "Draft survives offline refresh")
        #expect(store.threadDraft?.body == "Keep this thread body intact")
        #expect(store.threadDraft?.clientRequestID == threadKey)
        #expect(store.replyDraft?.body == "Keep this reply body intact")
        #expect(store.replyDraft?.clientRequestID == replyKey)
        #expect(await tokenStore.session == initialSession)
        #expect(await tokenStore.clearCount == 0)

        await refresher.setNextResult(.refreshed(refreshedSession))
        let retryThread = await store.submitThread { await coordinator.ensureValidSession() }
        let retryReply = await store.submitReply { await coordinator.ensureValidSession() }
        if case .failure(let err) = retryThread { Issue.record("Retry thread failed: \(err)") }
        if case .failure(let err) = retryReply { Issue.record("Retry reply failed: \(err)") }
        #expect(await remote.threadTokens == ["jwt-refreshed"])
        #expect(await remote.replyTokens == ["jwt-refreshed"])
    }
}
