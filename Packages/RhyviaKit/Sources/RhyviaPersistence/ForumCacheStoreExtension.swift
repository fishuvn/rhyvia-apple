import Foundation
import SwiftData
import RhyviaCore

extension RhyviaCacheStore: ForumCacheProtocol {
    public func saveThreads(_ threads: [ForumThreadSummary], fetchedAt: Date) throws {
        guard !threads.isEmpty else { return }
        let existing = try modelContext.fetch(FetchDescriptor<CachedForumThread>())
        var byID = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        let encoder = JSONEncoder()
        for thread in threads {
            guard let jsonData = try? encoder.encode(thread),
                  let jsonString = String(data: jsonData, encoding: .utf8) else { continue }
            if let current = byID[thread.id] {
                current.categoryID = thread.categoryID
                current.title = thread.title
                current.payloadJSON = jsonString
                current.lastAccessedAt = fetchedAt
                current.fetchedAt = fetchedAt
            } else {
                let inserted = CachedForumThread(
                    id: thread.id,
                    categoryID: thread.categoryID,
                    title: thread.title,
                    payloadJSON: jsonString,
                    lastAccessedAt: fetchedAt,
                    fetchedAt: fetchedAt
                )
                modelContext.insert(inserted)
                byID[thread.id] = inserted
            }
        }
        try pruneForumThreads(cap: RhyviaCacheBounds.maxCachedForumThreads)
        try modelContext.save()
    }

    public func readCachedThreads(
        categoryID: String?,
        searchQuery: String,
        now: Date = Date()
    ) -> CachedForumListSnapshot {
        let descriptor = FetchDescriptor<CachedForumThread>(
            sortBy: [SortDescriptor(\.lastAccessedAt, order: .reverse), SortDescriptor(\.id)]
        )
        let rows = (try? modelContext.fetch(descriptor)) ?? []
        guard !rows.isEmpty else {
            return CachedForumListSnapshot(threads: [], fetchedAt: nil, isStale: true)
        }
        let decoder = JSONDecoder()
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let decoded = rows.compactMap { row -> ForumThreadSummary? in
            try? decoder.decode(ForumThreadSummary.self, from: Data(row.payloadJSON.utf8))
        }.filter { thread in
            let matchesCat = categoryID == nil || thread.categoryID == categoryID
            let matchesQuery = query.isEmpty || thread.title.lowercased().contains(query)
            return matchesCat && matchesQuery
        }
        let oldest = rows.map(\.fetchedAt).min()
        let stale = oldest.map {
            RhyviaCacheBounds.isStale(cachedAt: $0, now: now, ttlSeconds: RhyviaCacheBounds.forumTTLSeconds)
        } ?? true
        return CachedForumListSnapshot(threads: decoded, fetchedAt: oldest, isStale: stale)
    }

    public func saveThreadDetail(_ thread: ForumThreadSummary, posts: [ForumPostItem], fetchedAt: Date) throws {
        try saveThreads([thread], fetchedAt: fetchedAt)
        let targetID = thread.id
        let predicate = #Predicate<CachedForumThread> { $0.id == targetID }
        guard let parent = try modelContext.fetch(FetchDescriptor<CachedForumThread>(predicate: predicate)).first else {
            return
        }
        let existingByID = Dictionary(uniqueKeysWithValues: parent.posts.map { ($0.id, $0) })
        let encoder = JSONEncoder()
        for post in posts {
            guard let jsonData = try? encoder.encode(post),
                  let jsonString = String(data: jsonData, encoding: .utf8) else { continue }
            if let existing = existingByID[post.id] {
                existing.payloadJSON = jsonString
                existing.createdAt = post.createdAt
            } else {
                let inserted = CachedForumPost(
                    id: post.id,
                    threadID: post.threadID,
                    createdAt: post.createdAt,
                    payloadJSON: jsonString,
                    thread: parent
                )
                modelContext.insert(inserted)
            }
        }
        try modelContext.save()
    }

    public func readThreadDetail(threadID: String, now: Date = Date()) -> CachedForumThreadSnapshot? {
        let predicate = #Predicate<CachedForumThread> { $0.id == threadID }
        let descriptor = FetchDescriptor<CachedForumThread>(predicate: predicate)
        guard let row = (try? modelContext.fetch(descriptor))?.first else {
            return nil
        }
        let decoder = JSONDecoder()
        guard let thread = try? decoder.decode(ForumThreadSummary.self, from: Data(row.payloadJSON.utf8)) else {
            return nil
        }
        let posts = row.posts
            .sorted { $0.createdAt < $1.createdAt }
            .compactMap { try? decoder.decode(ForumPostItem.self, from: Data($0.payloadJSON.utf8)) }
        let stale = RhyviaCacheBounds.isStale(
            cachedAt: row.fetchedAt,
            now: now,
            ttlSeconds: RhyviaCacheBounds.forumTTLSeconds
        )
        return CachedForumThreadSnapshot(thread: thread, posts: posts, fetchedAt: row.fetchedAt, isStale: stale)
    }

    public func saveAccountProfile(_ profile: UserProfile, cachedAt: Date = Date()) throws {
        let targetID = profile.id
        let predicate = #Predicate<CachedAccountProfile> { $0.userID == targetID }
        if let existing = try modelContext.fetch(FetchDescriptor<CachedAccountProfile>(predicate: predicate)).first {
            existing.username = profile.username
            existing.displayName = profile.displayName
            existing.bio = profile.bio
            existing.homeCountry = profile.homeCountry
            existing.role = profile.role
            existing.isBanned = profile.isBanned
            existing.cachedAt = cachedAt
        } else {
            modelContext.insert(
                CachedAccountProfile(
                    userID: profile.id,
                    username: profile.username,
                    displayName: profile.displayName,
                    bio: profile.bio,
                    homeCountry: profile.homeCountry,
                    role: profile.role,
                    isBanned: profile.isBanned,
                    cachedAt: cachedAt
                )
            )
        }
        try modelContext.save()
    }

    public func readAccountProfile(userID: String) -> UserProfile? {
        let predicate = #Predicate<CachedAccountProfile> { $0.userID == userID }
        let descriptor = FetchDescriptor<CachedAccountProfile>(predicate: predicate)
        guard let row = (try? modelContext.fetch(descriptor))?.first else {
            return nil
        }
        return UserProfile(
            id: row.userID,
            username: row.username,
            displayName: row.displayName,
            bio: row.bio,
            homeCountry: row.homeCountry,
            role: row.role,
            isBanned: row.isBanned
        )
    }

    public func forumThreadCount() -> Int {
        (try? modelContext.fetchCount(FetchDescriptor<CachedForumThread>())) ?? 0
    }

    private func pruneForumThreads(cap: Int) throws {
        let descriptor = FetchDescriptor<CachedForumThread>(
            sortBy: [SortDescriptor(\.lastAccessedAt, order: .reverse), SortDescriptor(\.id)]
        )
        let rows = try modelContext.fetch(descriptor)
        guard rows.count > cap else { return }
        for victim in rows.dropFirst(cap) {
            modelContext.delete(victim)
        }
    }
}
