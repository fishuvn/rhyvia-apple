import Foundation
import SwiftData
import RhyviaCore

@ModelActor
public actor RhyviaCacheStore: CatalogCacheProtocol {
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema([
            CachedGame.self,
            CachedSong.self,
            CachedSongChart.self,
            CachedRecentVenue.self,
            CachedViewportVenue.self,
            CachedAccountProfile.self,
            CachedForumThread.self,
            CachedForumPost.self,
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: schema, configurations: [config])
    }

    public func wipeAccountScopedData() throws {
        try modelContext.delete(model: CachedAccountProfile.self)
        try modelContext.save()
    }

    public func readGames(now: Date = Date()) -> CachedGamesSnapshot {
        let descriptor = FetchDescriptor<CachedGame>(
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.name)]
        )
        let rows = (try? modelContext.fetch(descriptor)) ?? []
        guard let oldestCachedAt = rows.map(\.cachedAt).min() else {
            return CachedGamesSnapshot(games: [], cachedAt: nil, isStale: true)
        }
        let stale = RhyviaCacheBounds.isStale(
            cachedAt: oldestCachedAt,
            now: now,
            ttlSeconds: RhyviaCacheBounds.gamesTTLSeconds
        )
        return CachedGamesSnapshot(
            games: rows.map(CachedSongQueryEngine.toDomainGame),
            cachedAt: oldestCachedAt,
            isStale: stale
        )
    }

    public func saveGames(_ games: [Game], fetchedAt: Date, cachedAt: Date = Date()) throws -> Bool {
        let existing = (try? modelContext.fetch(FetchDescriptor<CachedGame>())) ?? []
        if let maxFetched = existing.map(\.fetchedAt).max(), fetchedAt < maxFetched {
            return false
        }

        do {
            for row in existing {
                modelContext.delete(row)
            }
            for game in games {
                modelContext.insert(
                    CachedGame(
                        id: game.id,
                        slug: game.slug,
                        name: game.name,
                        shortName: game.shortName,
                        publisher: game.publisher,
                        accentColor: game.accentColor,
                        isActive: game.isActive,
                        sortOrder: game.sortOrder,
                        createdAt: game.createdAt,
                        cachedAt: cachedAt,
                        fetchedAt: fetchedAt
                    )
                )
            }
            try modelContext.save()
            return true
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    public func upsertSongs(_ songs: [Song], accessedAt: Date, fetchedAt: Date) throws {
        guard !songs.isEmpty else { return }
        do {
            let existingSongs = try modelContext.fetch(FetchDescriptor<CachedSong>())
            var byID = Dictionary(uniqueKeysWithValues: existingSongs.map { ($0.id, $0) })

            for song in songs {
                if let current = byID[song.id] {
                    if fetchedAt < current.fetchedAt {
                        continue
                    }
                    updateCachedSong(current, from: song, accessedAt: accessedAt, fetchedAt: fetchedAt)
                } else {
                    let inserted = makeCachedSong(from: song, accessedAt: accessedAt, fetchedAt: fetchedAt)
                    modelContext.insert(inserted)
                    byID[song.id] = inserted
                }
            }

            try pruneSongsToCap(RhyviaCacheBounds.maxCachedSongs)
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    /// Transactional helper used by tests to verify interrupted write rollback leaves prior cache intact.
    public func stageAndRollbackInterruptedWrite(song: Song, accessedAt: Date, fetchedAt: Date) {
        let inserted = makeCachedSong(from: song, accessedAt: accessedAt, fetchedAt: fetchedAt)
        modelContext.insert(inserted)
        modelContext.rollback()
    }

    public func touchSong(id: String, accessedAt: Date) throws {
        let predicate = #Predicate<CachedSong> { $0.id == id }
        let matches = try modelContext.fetch(FetchDescriptor<CachedSong>(predicate: predicate))
        guard let target = matches.first else { return }
        target.lastAccessedAt = accessedAt
        try modelContext.save()
    }

    public func readSong(id: String) -> Song? {
        let predicate = #Predicate<CachedSong> { $0.id == id }
        guard let row = (try? modelContext.fetch(FetchDescriptor<CachedSong>(predicate: predicate)))?.first else {
            return nil
        }
        return CachedSongQueryEngine.toDomainSong(row)
    }

    public func queryCachedSongs(_ query: SongSearchQuery) -> SongSearchResponse {
        let rows = (try? modelContext.fetch(FetchDescriptor<CachedSong>())) ?? []
        let allSongs = rows.map(CachedSongQueryEngine.toDomainSong)
        return CachedSongQueryEngine.filterAndPaginateSongs(allSongs, query: query.normalized())
    }

    public func songCount() -> Int {
        (try? modelContext.fetchCount(FetchDescriptor<CachedSong>())) ?? 0
    }

    public func chartCount() -> Int {
        (try? modelContext.fetchCount(FetchDescriptor<CachedSongChart>())) ?? 0
    }

    /// Deterministic LRU eviction with stable tie-breaking:
    /// keeps top `maxEntries` ordered by `lastAccessedAt DESC, id ASC`;
    /// cascade delete rule removes child `CachedSongChart` rows with zero orphans.
    private func pruneSongsToCap(_ maxEntries: Int) throws {
        let all = try modelContext.fetch(FetchDescriptor<CachedSong>())
        guard all.count > maxEntries else { return }
        let ordered = all.sorted { lhs, rhs in
            if lhs.lastAccessedAt != rhs.lastAccessedAt {
                return lhs.lastAccessedAt > rhs.lastAccessedAt
            }
            return lhs.id < rhs.id
        }
        for victim in ordered.dropFirst(maxEntries) {
            modelContext.delete(victim)
        }
    }

    private func makeCachedSong(from song: Song, accessedAt: Date, fetchedAt: Date) -> CachedSong {
        let entity = CachedSong(
            id: song.id,
            gameID: song.gameID,
            gameSlug: song.gameSlug,
            gameName: song.gameName,
            externalID: song.externalID,
            title: song.title,
            artist: song.artist,
            genre: song.genre,
            bpmText: song.bpmText,
            versionAdded: song.versionAdded,
            releaseDate: song.releaseDate,
            jacketURL: song.jacketURL,
            youtubeURL: song.youtubeURL,
            isLocked: song.isLocked,
            maxLevel: song.maxLevel,
            minLevel: song.minLevel,
            lastAccessedAt: accessedAt,
            fetchedAt: fetchedAt
        )
        var chartEntities: [CachedSongChart] = []
        chartEntities.reserveCapacity(song.charts.count)
        for chart in song.charts {
            chartEntities.append(Self.makeChartEntity(chart, parent: entity))
        }
        entity.charts = chartEntities
        return entity
    }

    private func updateCachedSong(
        _ target: CachedSong,
        from song: Song,
        accessedAt: Date,
        fetchedAt: Date
    ) {
        target.gameID = song.gameID
        target.gameSlug = song.gameSlug
        target.gameName = song.gameName
        target.externalID = song.externalID
        target.title = song.title
        target.artist = song.artist
        target.genre = song.genre
        target.bpmText = song.bpmText
        target.versionAdded = song.versionAdded
        target.releaseDate = song.releaseDate
        target.jacketURL = song.jacketURL
        target.youtubeURL = song.youtubeURL
        target.isLocked = song.isLocked
        target.maxLevel = song.maxLevel
        target.minLevel = song.minLevel
        target.lastAccessedAt = accessedAt
        target.fetchedAt = fetchedAt

        for oldChart in target.charts {
            modelContext.delete(oldChart)
        }
        var updatedCharts: [CachedSongChart] = []
        updatedCharts.reserveCapacity(song.charts.count)
        for chart in song.charts {
            updatedCharts.append(Self.makeChartEntity(chart, parent: target))
        }
        target.charts = updatedCharts
    }

    private static func makeChartEntity(_ chart: SongChart, parent: CachedSong) -> CachedSongChart {
        CachedSongChart(
            id: chart.id,
            chartType: chart.chartType,
            difficulty: chart.difficulty,
            levelDisplay: chart.levelDisplay,
            levelValue: chart.levelValue,
            noteDesigner: chart.noteDesigner,
            totalNotes: chart.totalNotes,
            youtubeURL: chart.youtubeURL,
            song: parent
        )
    }
}
