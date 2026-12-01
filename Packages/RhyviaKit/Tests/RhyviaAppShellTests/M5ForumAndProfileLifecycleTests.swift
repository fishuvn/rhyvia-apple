import Foundation
import Testing
@testable import RhyviaAppShell
@testable import RhyviaAuth
@testable import RhyviaCore
@testable import RhyviaNetworking
@testable import RhyviaPersistence

private actor FakeForumRemote: ForumRemoteDataSource {
    var threadsByOffset: [Int: [ForumThreadSummary]] = [:]
    var detailByID: [String: ForumThreadSummary] = [:]
    var postsByThread: [String: [ForumPostItem]] = [:]
    var fetchShouldFail = false
    var nextThreadOutcome: Result<ForumThreadSummary, AppError>?
    var capturedThreadKeys: [String] = []

    func setThreads(_ map: [Int: [ForumThreadSummary]]) { threadsByOffset = map }
    func setDetails(_ map: [String: ForumThreadSummary]) { detailByID = map }
    func setPosts(_ map: [String: [ForumPostItem]]) { postsByThread = map }
    func setFetchShouldFail(_ fail: Bool) { fetchShouldFail = fail }
    func setNextThreadOutcome(_ res: Result<ForumThreadSummary, AppError>?) { nextThreadOutcome = res }
    func getCapturedThreadKeys() -> [String] { capturedThreadKeys }

    func fetchCategories() async -> Result<[ForumCategory], AppError> {
        .success(CanonicalForumCategories.defaultCategories)
    }

    func fetchThreads(query: ForumThreadQuery, accessToken: String?) async -> Result<[ForumThreadSummary], AppError> {
        if fetchShouldFail {
            return .failure(AppError(code: .unavailable, message: "Offline", retryable: true))
        }
        return .success(threadsByOffset[query.offset] ?? [])
    }

    func fetchThreadByID(_ threadID: String, accessToken: String?) async -> Result<ForumThreadSummary, AppError> {
        if let found = detailByID[threadID] { return .success(found) }
        return .failure(AppError(code: .notFound, message: "Not found", retryable: false))
    }

    func fetchThreadPosts(
        threadID: String,
        limit: Int,
        offset: Int,
        accessToken: String?
    ) async -> Result<[ForumPostItem], AppError> {
        let all = postsByThread[threadID] ?? []
        return .success(Array(all.dropFirst(offset).prefix(limit)))
    }

    func createThread(
        accessToken: String,
        authorID: String,
        draft: ForumThreadDraft
    ) async -> Result<ForumThreadSummary, AppError> {
        capturedThreadKeys.append(draft.clientRequestID)
        if let nextThreadOutcome { return nextThreadOutcome }
        return .success(
            ForumThreadSummary(
                id: "99999999-9999-4999-8999-999999999999",
                categoryID: draft.categoryID,
                title: draft.title,
                body: draft.body,
                lastActivityAt: "2026-12-01T16:00:00Z",
                createdAt: "2026-12-01T16:00:00Z"
            )
        )
    }

    func createReply(
        accessToken: String,
        authorID: String,
        draft: ForumReplyDraft
    ) async -> Result<ForumPostItem, AppError> {
        .success(
            ForumPostItem(
                id: "88888888-8888-4888-8888-888888888888",
                threadID: draft.threadID,
                body: draft.body,
                createdAt: "2026-12-01T16:01:00Z"
            )
        )
    }
}

private actor FakeProfileAccountRemote: ProfileRemoteDataSource, AccountLifecycleRemoteDataSource {
    var profile = UserProfile(
        id: "11111111-1111-4111-8111-111111111111",
        username: "fishu",
        displayName: "Fishu",
        bio: "Hi",
        homeCountry: "VN"
    )
    var nextDeleteOutcome: Result<AccountDeletionResult, AppError> = .success(AccountDeletionResult(deleted: true))
    var deleteCalls = 0

    func setNextDeleteOutcome(_ res: Result<AccountDeletionResult, AppError>) { nextDeleteOutcome = res }
    func getDeleteCalls() -> Int { deleteCalls }

    func fetchMyProfile(accessToken: String, userID: String) async -> Result<UserProfile, AppError> {
        .success(profile)
    }

    func updateMyProfile(
        accessToken: String,
        userID: String,
        draft: ProfileEditDraft
    ) async -> Result<UserProfile, AppError> {
        let norm = draft.normalized()
        profile = UserProfile(
            id: profile.id,
            username: norm.username,
            displayName: norm.displayName,
            bio: norm.bio,
            homeCountry: norm.homeCountry.isEmpty ? nil : norm.homeCountry
        )
        return .success(profile)
    }

    func deleteAccount(accessToken: String, confirmation: String) async -> Result<AccountDeletionResult, AppError> {
        deleteCalls += 1
        return nextDeleteOutcome
    }
}

private actor SignOutCounter {
    var count = 0
    func increment() { count += 1 }
    func value() -> Int { count }
}

@Suite("M5 Forum, Profile & Account Lifecycle Stores")
struct M5ForumAndProfileLifecycleTests {
    private let userA = StoredAuthSession(
        userID: "11111111-1111-4111-8111-111111111111",
        accessToken: "jwt-a",
        refreshToken: "ref-a",
        expiresAtEpochSec: 2_000_000
    )
    private let userB = StoredAuthSession(
        userID: "22222222-2222-4222-8222-222222222222",
        accessToken: "jwt-b",
        refreshToken: "ref-b",
        expiresAtEpochSec: 2_000_000
    )
    private let threadID = "33333333-3333-4333-8333-333333333333"
    private let postID = "44444444-4444-4444-8444-444444444444"
    private let catID = "00000000-0000-4000-8000-000000000001"

    private func makeSampleThreads() -> (open: ForumThreadSummary, locked: ForumThreadSummary) {
        let openThread = ForumThreadSummary(
            id: threadID,
            categoryID: catID,
            title: "Cab report",
            body: "Body text",
            lastActivityAt: "2026-12-01T15:00:00Z",
            createdAt: "2026-12-01T14:00:00Z"
        )
        let lockedThread = ForumThreadSummary(
            id: "55555555-5555-4555-8555-555555555555",
            categoryID: catID,
            title: "Locked",
            body: "Body text",
            isLocked: true,
            lastActivityAt: "2026-12-01T15:00:00Z",
            createdAt: "2026-12-01T14:00:00Z"
        )
        return (openThread, lockedThread)
    }

    @Test("Forum store handles deep-link target post highlight and locked thread guard")
    @MainActor
    func forumDeepLinkAndLockedGuard() async {
        let remote = FakeForumRemote()
        let (openThread, lockedThread) = makeSampleThreads()
        await remote.setThreads([0: [openThread, lockedThread]])
        await remote.setDetails([openThread.id: openThread, lockedThread.id: lockedThread])
        let replyItem = ForumPostItem(
            id: postID,
            threadID: openThread.id,
            body: "Reply 1",
            createdAt: "2026-12-01T15:01:00Z"
        )
        await remote.setPosts([openThread.id: [replyItem]])

        let store = ForumStore(remote: remote, pageSize: 2, clock: { Date(timeIntervalSince1970: 1_000_000) })
        await store.loadThreads(session: userA)
        #expect(store.threads.count == 2)

        await store.openThread(threadID: openThread.id, targetPostID: postID, session: userA)
        #expect(store.activeDetail?.highlightedPostID == postID)
        let missingPostID = "66666666-6666-4666-8666-666666666666"
        await store.openThread(threadID: openThread.id, targetPostID: missingPostID, session: userA)
        #expect(store.activeDetail?.targetPostUnavailableBanner != nil)

        await store.openThread(threadID: lockedThread.id, session: userA)
        store.replyDraft?.body = "Blocked"
        let lockedRes = await store.submitReply(session: userA)
        if case .failure(let err) = lockedRes {
            #expect(err.code == .forbidden)
        } else {
            Issue.record("Expected forbidden")
        }
    }

    @Test("Forum store preserves client_request_id across retries and clears draft on user switch")
    @MainActor
    func forumIdempotentRetryAndUserSwitch() async {
        let remote = FakeForumRemote()
        let store = ForumStore(remote: remote, pageSize: 2, clock: { Date(timeIntervalSince1970: 1_000_000) })
        store.startThreadDraft(categoryID: catID)
        store.threadDraft?.title = "New thread"
        store.threadDraft?.body = "Thread body content"
        let key = store.threadDraft?.clientRequestID ?? ""
        await remote.setNextThreadOutcome(.failure(AppError(code: .unavailable, message: "Timeout", retryable: true)))
        _ = await store.submitThread(session: userA)
        await remote.setNextThreadOutcome(.failure(AppError(code: .conflict, message: "Duplicate", retryable: false)))
        _ = await store.submitThread(session: userA)
        #expect(await remote.getCapturedThreadKeys() == [key, key])
        #expect(store.threadWriteState == .succeeded(nil, idempotentDuplicate: true))

        store.syncSession(userB)
        #expect(store.threadDraft == nil)
    }

    @Test("Profile store saves permitted edits, handles sign-out, and clears local state only after confirmed delete")
    @MainActor
    func profileSaveSignOutAndDelete() async {
        let remote = FakeProfileAccountRemote()
        let counter = SignOutCounter()
        let store = ProfileAndAccountStore(
            profileRemote: remote,
            accountRemote: remote,
            performLocalSignOut: { _ in await counter.increment() },
            clock: { Date(timeIntervalSince1970: 1_000_000) }
        )
        await store.loadProfile(session: userA)
        #expect(store.profile?.username == "fishu")

        store.draft?.displayName = "Fishu Updated"
        _ = await store.saveProfile(session: userA)
        #expect(store.saveState == .saved)

        await remote.setNextDeleteOutcome(.failure(AppError(code: .conflict, message: "Sole admin", retryable: false)))
        _ = await store.deleteAccount(session: userA, confirmationText: "DELETE")
        #expect(await counter.value() == 0)

        let beforeBadConfirm = await remote.getDeleteCalls()
        _ = await store.deleteAccount(session: userA, confirmationText: "wrong")
        #expect(await remote.getDeleteCalls() == beforeBadConfirm)

        await remote.setNextDeleteOutcome(.success(AccountDeletionResult(deleted: true)))
        _ = await store.deleteAccount(session: userA, confirmationText: "DELETE")
        #expect(await counter.value() == 1)
        if case .deleted(let res) = store.accountActionState {
            #expect(res.deleted == true)
        } else {
            Issue.record("Expected deleted")
        }

        let beforeSignOut = await remote.getDeleteCalls()
        await store.signOut(session: userB)
        #expect(await remote.getDeleteCalls() == beforeSignOut)
        #expect(await counter.value() == 2)
        #expect(store.accountActionState == .signedOut)
    }
}
