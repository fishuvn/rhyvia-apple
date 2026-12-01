import Foundation
import SwiftData
import RhyviaCore

/// Bounded read-through offline cache models (ADR-0004).
/// Isolated inside `@ModelActor` for strict Swift 6 concurrency safety.
@Model
public final class CachedGame {
    @Attribute(.unique) public var id: String
    public var slug: String
    public var name: String
    public var shortName: String
    public var publisher: String
    public var accentColor: String?
    public var isActive: Bool
    public var sortOrder: Int
    public var createdAt: String?
    public var cachedAt: Date
    public var fetchedAt: Date

    public init(
        id: String,
        slug: String,
        name: String,
        shortName: String,
        publisher: String,
        accentColor: String? = nil,
        isActive: Bool = true,
        sortOrder: Int,
        createdAt: String? = nil,
        cachedAt: Date = Date(),
        fetchedAt: Date = Date()
    ) {
        self.id = id
        self.slug = slug
        self.name = name
        self.shortName = shortName
        self.publisher = publisher
        self.accentColor = accentColor
        self.isActive = isActive
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.cachedAt = cachedAt
        self.fetchedAt = fetchedAt
    }
}

@Model
public final class CachedSong {
    @Attribute(.unique) public var id: String
    public var gameID: String
    public var gameSlug: String
    public var gameName: String
    public var externalID: String?
    public var title: String
    public var artist: String
    public var genre: String
    public var bpmText: String?
    public var versionAdded: String?
    public var releaseDate: String?
    public var jacketURL: String?
    public var youtubeURL: String?
    public var isLocked: Bool
    public var maxLevel: Double?
    public var minLevel: Double?
    public var lastAccessedAt: Date
    public var fetchedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \CachedSongChart.song)
    public var charts: [CachedSongChart]

    public init(
        id: String,
        gameID: String,
        gameSlug: String,
        gameName: String,
        externalID: String? = nil,
        title: String,
        artist: String,
        genre: String = "",
        bpmText: String? = nil,
        versionAdded: String? = nil,
        releaseDate: String? = nil,
        jacketURL: String? = nil,
        youtubeURL: String? = nil,
        isLocked: Bool = false,
        maxLevel: Double? = nil,
        minLevel: Double? = nil,
        lastAccessedAt: Date = Date(),
        fetchedAt: Date = Date(),
        charts: [CachedSongChart] = []
    ) {
        self.id = id
        self.gameID = gameID
        self.gameSlug = gameSlug
        self.gameName = gameName
        self.externalID = externalID
        self.title = title
        self.artist = artist
        self.genre = genre
        self.bpmText = bpmText
        self.versionAdded = versionAdded
        self.releaseDate = releaseDate
        self.jacketURL = jacketURL
        self.youtubeURL = youtubeURL
        self.isLocked = isLocked
        self.maxLevel = maxLevel
        self.minLevel = minLevel
        self.lastAccessedAt = lastAccessedAt
        self.fetchedAt = fetchedAt
        self.charts = charts
    }
}

@Model
public final class CachedSongChart {
    @Attribute(.unique) public var id: String
    public var chartType: String
    public var difficulty: String
    public var levelDisplay: String
    public var levelValue: Double?
    public var noteDesigner: String?
    public var totalNotes: Int?
    public var youtubeURL: String?
    public var song: CachedSong?

    public init(
        id: String,
        chartType: String,
        difficulty: String,
        levelDisplay: String,
        levelValue: Double? = nil,
        noteDesigner: String? = nil,
        totalNotes: Int? = nil,
        youtubeURL: String? = nil,
        song: CachedSong? = nil
    ) {
        self.id = id
        self.chartType = chartType
        self.difficulty = difficulty
        self.levelDisplay = levelDisplay
        self.levelValue = levelValue
        self.noteDesigner = noteDesigner
        self.totalNotes = totalNotes
        self.youtubeURL = youtubeURL
        self.song = song
    }
}

@Model
public final class CachedRecentVenue {
    @Attribute(.unique) public var id: String
    public var slug: String
    public var name: String
    public var city: String
    public var countryCode: String
    public var payloadJSON: String
    public var lastViewedAt: Date

    public init(
        id: String,
        slug: String,
        name: String,
        city: String,
        countryCode: String,
        payloadJSON: String,
        lastViewedAt: Date = Date()
    ) {
        self.id = id
        self.slug = slug
        self.name = name
        self.city = city
        self.countryCode = countryCode
        self.payloadJSON = payloadJSON
        self.lastViewedAt = lastViewedAt
    }
}

@Model
public final class CachedAccountProfile {
    @Attribute(.unique) public var userID: String
    public var username: String
    public var displayName: String?
    public var role: String
    public var isBanned: Bool
    public var cachedAt: Date

    public init(
        userID: String,
        username: String,
        displayName: String?,
        role: String,
        isBanned: Bool,
        cachedAt: Date = Date()
    ) {
        self.userID = userID
        self.username = username
        self.displayName = displayName
        self.role = role
        self.isBanned = isBanned
        self.cachedAt = cachedAt
    }
}

public enum RhyviaCacheBounds {
    public static let maxCachedSongs = 500
    public static let maxCachedVenues = 50
    public static let gamesTTLSeconds: TimeInterval = 24 * 60 * 60
    public static let songsTTLSeconds: TimeInterval = 7 * 24 * 60 * 60

    public static func isStale(cachedAt: Date, now: Date, ttlSeconds: TimeInterval) -> Bool {
        now.timeIntervalSince(cachedAt) > ttlSeconds
    }
}

public struct CachedGamesSnapshot: Equatable, Sendable {
    public let games: [Game]
    public let cachedAt: Date?
    public let isStale: Bool

    public init(games: [Game], cachedAt: Date?, isStale: Bool) {
        self.games = games
        self.cachedAt = cachedAt
        self.isStale = isStale
    }
}

public protocol CatalogCacheProtocol: Sendable {
    func readGames(now: Date) async -> CachedGamesSnapshot
    func saveGames(_ games: [Game], fetchedAt: Date, cachedAt: Date) async throws -> Bool
    func upsertSongs(_ songs: [Song], accessedAt: Date, fetchedAt: Date) async throws
    func touchSong(id: String, accessedAt: Date) async throws
    func readSong(id: String) async -> Song?
    func queryCachedSongs(_ query: SongSearchQuery) async -> SongSearchResponse
    func songCount() async -> Int
    func chartCount() async -> Int
}

@ModelActor
public actor RhyviaCacheStore: CatalogCacheProtocol {
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema([
            CachedGame.self,
            CachedSong.self,
            CachedSongChart.self,
            CachedRecentVenue.self,
            CachedAccountProfile.self,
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
            games: rows.map(Self.toDomainGame),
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
        return Self.toDomainSong(row)
    }

    public func queryCachedSongs(_ query: SongSearchQuery) -> SongSearchResponse {
        let rows = (try? modelContext.fetch(FetchDescriptor<CachedSong>())) ?? []
        let allSongs = rows.map(Self.toDomainSong)
        return Self.filterAndPaginateSongs(allSongs, query: query.normalized())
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
        let chartEntities = song.charts.map { chart in
            CachedSongChart(
                id: chart.id,
                chartType: chart.chartType,
                difficulty: chart.difficulty,
                levelDisplay: chart.levelDisplay,
                levelValue: chart.levelValue,
                noteDesigner: chart.noteDesigner,
                totalNotes: chart.totalNotes,
                youtubeURL: chart.youtubeURL,
                song: entity
            )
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
        target.charts = song.charts.map { chart in
            CachedSongChart(
                id: chart.id,
                chartType: chart.chartType,
                difficulty: chart.difficulty,
                levelDisplay: chart.levelDisplay,
                levelValue: chart.levelValue,
                noteDesigner: chart.noteDesigner,
                totalNotes: chart.totalNotes,
                youtubeURL: chart.youtubeURL,
                song: target
            )
        }
    }

    private static func toDomainGame(_ row: CachedGame) -> Game {
        Game(
            id: row.id,
            slug: row.slug,
            name: row.name,
            shortName: row.shortName,
            publisher: row.publisher,
            accentColor: row.accentColor,
            isActive: row.isActive,
            sortOrder: row.sortOrder,
            createdAt: row.createdAt
        )
    }

    private static func toDomainSong(_ row: CachedSong) -> Song {
        let sortedCharts = row.charts.sorted { lhs, rhs in
            let leftVal = lhs.levelValue ?? .greatestFiniteMagnitude
            let rightVal = rhs.levelValue ?? .greatestFiniteMagnitude
            if leftVal != rightVal { return leftVal < rightVal }
            return lhs.id < rhs.id
        }
        return Song(
            id: row.id,
            gameID: row.gameID,
            gameSlug: row.gameSlug,
            gameName: row.gameName,
            externalID: row.externalID,
            title: row.title,
            artist: row.artist,
            genre: row.genre,
            bpmText: row.bpmText,
            versionAdded: row.versionAdded,
            releaseDate: row.releaseDate,
            jacketURL: row.jacketURL,
            youtubeURL: row.youtubeURL,
            isLocked: row.isLocked,
            charts: sortedCharts.map { chart in
                SongChart(
                    id: chart.id,
                    chartType: chart.chartType,
                    difficulty: chart.difficulty,
                    levelDisplay: chart.levelDisplay,
                    levelValue: chart.levelValue,
                    noteDesigner: chart.noteDesigner,
                    totalNotes: chart.totalNotes,
                    youtubeURL: chart.youtubeURL
                )
            },
            maxLevel: row.maxLevel,
            minLevel: row.minLevel
        )
    }

    private static func filterAndPaginateSongs(
        _ allSongs: [Song],
        query: SongSearchQuery
    ) -> SongSearchResponse {
        let gameFiltered: [Song]
        if let slug = query.gameSlug {
            gameFiltered = allSongs.filter { $0.gameSlug.caseInsensitiveCompare(slug) == .orderedSame }
        } else {
            gameFiltered = allSongs
        }

        let facets: SongFacets? = query.includeFacets ? SongFacets(
            genres: Array(Set(gameFiltered.map(\.genre).map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }.filter { !$0.isEmpty })).sorted(),
            versions: Array(Set(gameFiltered.compactMap {
                $0.versionAdded?.trimmingCharacters(in: .whitespacesAndNewlines)
            }.filter { !$0.isEmpty })).sorted()
        ) : nil

        let matched = gameFiltered.filter { matchesFilters($0, query: query) }
        let sorted = sortSongs(matched, sort: query.sort)
        let totalCount = sorted.count
        let totalPages = totalCount == 0 ? 0 : Int(ceil(Double(totalCount) / Double(query.limit)))
        let offset = max(0, (query.page - 1) * query.limit)
        let pageItems: [Song]
        if offset >= totalCount {
            pageItems = []
        } else {
            pageItems = Array(sorted[offset..<min(offset + query.limit, totalCount)])
        }

        return SongSearchResponse(
            songs: pageItems,
            totalCount: totalCount,
            page: query.page,
            limit: query.limit,
            totalPages: totalPages,
            configured: true,
            facets: facets
        )
    }

    private static func matchesFilters(_ song: Song, query: SongSearchQuery) -> Bool {
        if let text = query.query {
            let hit = song.title.localizedCaseInsensitiveContains(text)
                || song.artist.localizedCaseInsensitiveContains(text)
                || song.genre.localizedCaseInsensitiveContains(text)
            if !hit { return false }
        }
        if let genre = query.genre, song.genre.caseInsensitiveCompare(genre) != .orderedSame {
            return false
        }
        if let version = query.version {
            guard let songVersion = song.versionAdded,
                  songVersion.caseInsensitiveCompare(version) == .orderedSame else {
                return false
            }
        }
        if query.difficulty != nil || query.minLevel != nil || query.maxLevel != nil {
            let chartMatches = song.charts.contains { chart in
                let diffOK = query.difficulty.map {
                    chart.difficulty.caseInsensitiveCompare($0) == .orderedSame
                } ?? true
                let minOK = query.minLevel.map { minVal in
                    guard let level = chart.levelValue else { return false }
                    return level >= minVal
                } ?? true
                let maxOK = query.maxLevel.map { maxVal in
                    guard let level = chart.levelValue else { return false }
                    return level <= maxVal
                } ?? true
                return diffOK && minOK && maxOK
            }
            if !chartMatches { return false }
        }
        return true
    }

    private static func sortSongs(_ songs: [Song], sort: SongSortOption) -> [Song] {
        switch sort {
        case .releaseDateDesc:
            songs.sorted { lhs, rhs in
                let lDate = lhs.releaseDate ?? ""
                let rDate = rhs.releaseDate ?? ""
                if lDate != rDate { return lDate > rDate }
                let lTitle = lhs.title.lowercased()
                let rTitle = rhs.title.lowercased()
                if lTitle != rTitle { return lTitle < rTitle }
                return lhs.id < rhs.id
            }
        case .levelDesc:
            songs.sorted { lhs, rhs in
                let lVal = lhs.maxLevel ?? -.infinity
                let rVal = rhs.maxLevel ?? -.infinity
                if lVal != rVal { return lVal > rVal }
                let lTitle = lhs.title.lowercased()
                let rTitle = rhs.title.lowercased()
                if lTitle != rTitle { return lTitle < rTitle }
                return lhs.id < rhs.id
            }
        case .levelAsc:
            songs.sorted { lhs, rhs in
                let lVal = lhs.minLevel ?? .infinity
                let rVal = rhs.minLevel ?? .infinity
                if lVal != rVal { return lVal < rVal }
                let lTitle = lhs.title.lowercased()
                let rTitle = rhs.title.lowercased()
                if lTitle != rTitle { return lTitle < rTitle }
                return lhs.id < rhs.id
            }
        case .titleAsc:
            songs.sorted { lhs, rhs in
                let lTitle = lhs.title.lowercased()
                let rTitle = rhs.title.lowercased()
                if lTitle != rTitle { return lTitle < rTitle }
                return lhs.id < rhs.id
            }
        }
    }
}
