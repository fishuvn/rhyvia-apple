import Foundation
import Testing
@testable import RhyviaCore
@testable import RhyviaPersistence

@Suite("M5 Forum & Profile SwiftData Cache")
struct ForumCacheStoreTests {
    @Test("Caches forum threads with LRU cap, cascade posts, and wipes account profile on sign-out")
    func forumCacheAndProfileWipe() async throws {
        let container = try RhyviaCacheStore.makeContainer(inMemory: true)
        let store = RhyviaCacheStore(modelContainer: container)
        let now = Date(timeIntervalSince1970: 1_000_000)

        let threads = (1...55).map { idx in
            let suffix = String(format: "%012d", idx)
            return ForumThreadSummary(
                id: "11111111-1111-4111-8111-\(suffix)",
                categoryID: "00000000-0000-4000-8000-000000000001",
                title: "Thread #\(idx)",
                body: "Body \(idx)",
                lastActivityAt: "2026-12-01T15:00:00Z",
                createdAt: "2026-12-01T14:00:00Z",
                author: ForumAuthorSummary(id: "u1", username: "player1", displayName: "Player 1")
            )
        }
        try await store.saveThreads(threads, fetchedAt: now)
        #expect(await store.forumThreadCount() == RhyviaCacheBounds.maxCachedForumThreads)

        let firstThread = try #require(threads.first)
        let post = ForumPostItem(
            id: "22222222-2222-4222-8222-222222222222",
            threadID: firstThread.id,
            body: "Cached reply",
            createdAt: "2026-12-01T15:05:00Z"
        )
        try await store.saveThreadDetail(firstThread, posts: [post], fetchedAt: now)
        let detail = await store.readThreadDetail(threadID: firstThread.id, now: now.addingTimeInterval(30))
        #expect(detail?.thread.title == "Thread #1")
        #expect(detail?.posts.count == 1)
        #expect(detail?.isStale == false)

        let profile = UserProfile(id: "u1", username: "player1", bio: "Hi", homeCountry: "JP")
        try await store.saveAccountProfile(profile, cachedAt: now)
        #expect(await store.readAccountProfile(userID: "u1")?.homeCountry == "JP")
        try await store.wipeAccountScopedData()
        #expect(await store.readAccountProfile(userID: "u1") == nil)
    }
}
