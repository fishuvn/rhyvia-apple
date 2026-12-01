import Foundation
import Testing
import RhyviaCore
import RhyviaPersistence

@Suite("RhyviaCacheStore Bounded Offline Cache")
struct CatalogCacheStoreTests {
    private func makeSong(
        index: Int,
        gameSlug: String = "maimai-dx",
        title: String? = nil,
        level: Double? = nil
    ) -> Song {
        let songID = String(format: "song-%04d", index)
        let resolvedLevel = level ?? Double(12 + (index % 4))
        return Song(
            id: songID,
            gameID: "game-\(gameSlug)",
            gameSlug: gameSlug,
            gameName: gameSlug == "maimai-dx" ? "maimai DX" : "SOUND VOLTEX",
            title: title ?? String(format: "Song %04d", index),
            artist: "Artist \(index)",
            genre: index.isMultiple(of: 2) ? "ORIGINAL" : "VARIETY",
            bpmText: "180",
            versionAdded: "PRiSM",
            releaseDate: String(format: "2025-01-%02d", (index % 28) + 1),
            charts: [
                SongChart(
                    id: "\(songID)-expert",
                    chartType: "DX",
                    difficulty: "EXPERT",
                    levelDisplay: "12",
                    levelValue: 12.0
                ),
                SongChart(
                    id: "\(songID)-master",
                    chartType: "DX",
                    difficulty: "MASTER",
                    levelDisplay: "\(Int(resolvedLevel))",
                    levelValue: resolvedLevel
                ),
            ],
            maxLevel: resolvedLevel,
            minLevel: 12.0
        )
    }

    @Test("Enforces 500-song cap with deterministic LRU tie-breaking, touch preservation, and cascade chart cleanup")
    func enforcesCapAndCascadeEviction() async throws {
        let container = try RhyviaCacheStore.makeContainer(inMemory: true)
        let store = RhyviaCacheStore(modelContainer: container)
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

        let batch1 = (1...500).map { makeSong(index: $0) }
        try await store.upsertSongs(batch1, accessedAt: baseDate, fetchedAt: baseDate)
        #expect(await store.songCount() == 500)
        #expect(await store.chartCount() == 1000)

        // Touch song-0499 so it survives eviction over older untouched entries
        try await store.touchSong(id: "song-0499", accessedAt: baseDate.addingTimeInterval(50))

        let batch2 = (501...520).map { makeSong(index: $0) }
        try await store.upsertSongs(
            batch2,
            accessedAt: baseDate.addingTimeInterval(10),
            fetchedAt: baseDate.addingTimeInterval(10)
        )

        #expect(await store.songCount() == 500)
        // Zero orphaned charts: 500 songs * 2 charts each == 1000
        #expect(await store.chartCount() == 1000)
        #expect(await store.readSong(id: "song-0499") != nil)
        #expect(await store.readSong(id: "song-0500") == nil)
        #expect(await store.readSong(id: "song-0001") != nil)
        #expect(await store.readSong(id: "song-0520") != nil)
    }

    @Test("Enforces 24h games TTL freshness, stale state, and prevents older responses overwriting newer records")
    func enforcesTTLAndOlderResponseProtection() async throws {
        let container = try RhyviaCacheStore.makeContainer(inMemory: true)
        let store = RhyviaCacheStore(modelContainer: container)
        let baseTime = Date(timeIntervalSince1970: 1_700_000_000)

        let newer = [
            Game(
                id: "g1",
                slug: "maimai-dx",
                name: "maimai DX New",
                shortName: "maimai DX",
                publisher: "SEGA",
                sortOrder: 1
            ),
        ]
        let older = [
            Game(
                id: "g1",
                slug: "maimai-dx",
                name: "maimai DX Stale",
                shortName: "maimai DX",
                publisher: "SEGA",
                sortOrder: 1
            ),
        ]

        let savedNewer = try await store.saveGames(newer, fetchedAt: baseTime.addingTimeInterval(5), cachedAt: baseTime)
        let savedOlder = try await store.saveGames(older, fetchedAt: baseTime, cachedAt: baseTime)
        #expect(savedNewer == true)
        #expect(savedOlder == false)

        let fresh = await store.readGames(now: baseTime.addingTimeInterval(RhyviaCacheBounds.gamesTTLSeconds - 1))
        #expect(fresh.isStale == false)
        #expect(fresh.games.first?.name == "maimai DX New")

        let stale = await store.readGames(now: baseTime.addingTimeInterval(RhyviaCacheBounds.gamesTTLSeconds + 1))
        #expect(stale.isStale == true)
        #expect(stale.games.first?.name == "maimai DX New")

        let newerSong = makeSong(index: 1, title: "Newer Title")
        let olderSong = makeSong(index: 1, title: "Older Title")
        try await store.upsertSongs(
            [newerSong],
            accessedAt: baseTime.addingTimeInterval(2),
            fetchedAt: baseTime.addingTimeInterval(2)
        )
        try await store.upsertSongs(
            [olderSong],
            accessedAt: baseTime.addingTimeInterval(3),
            fetchedAt: baseTime.addingTimeInterval(1)
        )
        #expect(await store.readSong(id: "song-0001")?.title == "Newer Title")
    }

    @Test("Supports offline queries, interrupted-write rollback, and concurrent refreshes")
    func supportsOfflineQueriesRollbackAndConcurrency() async throws {
        let container = try RhyviaCacheStore.makeContainer(inMemory: true)
        let store = RhyviaCacheStore(modelContainer: container)
        let baseTime = Date(timeIntervalSince1970: 1_700_000_000)

        let seed = [
            makeSong(index: 1, gameSlug: "maimai-dx", title: "Altale", level: 13.7),
            makeSong(index: 2, gameSlug: "maimai-dx", title: "Pandora Paradoxxx", level: 15.0),
            makeSong(index: 3, gameSlug: "sound-voltex", title: "Lachryma", level: 20.0),
        ]
        try await store.upsertSongs(seed, accessedAt: baseTime, fetchedAt: baseTime)

        let offline = await store.queryCachedSongs(
            SongSearchQuery(
                gameSlug: "maimai-dx",
                minLevel: 13.5,
                sort: .levelDesc,
                includeFacets: true
            )
        )
        #expect(offline.songs.map(\.title) == ["Pandora Paradoxxx", "Altale"])
        #expect(offline.facets?.versions == ["PRiSM"])

        // Interrupted write rolled back cleanly
        let interrupted = makeSong(index: 999, title: "Rolled Back")
        await store.stageAndRollbackInterruptedWrite(song: interrupted, accessedAt: baseTime, fetchedAt: baseTime)
        #expect(await store.readSong(id: "song-0999") == nil)
        #expect(await store.songCount() == 3)

        // Concurrent refresh batches serialized safely by @ModelActor
        try await withThrowingTaskGroup(of: Void.self) { group in
            for worker in 1...6 {
                let batch = ((worker * 100)...(worker * 100 + 25)).map { makeSong(index: $0) }
                let timestamp = baseTime.addingTimeInterval(Double(worker))
                group.addTask {
                    try await store.upsertSongs(batch, accessedAt: timestamp, fetchedAt: timestamp)
                }
            }
            try await group.waitForAll()
        }

        let finalSongs = await store.songCount()
        let finalCharts = await store.chartCount()
        #expect(finalSongs <= RhyviaCacheBounds.maxCachedSongs)
        #expect(finalCharts == finalSongs * 2)
    }
}
