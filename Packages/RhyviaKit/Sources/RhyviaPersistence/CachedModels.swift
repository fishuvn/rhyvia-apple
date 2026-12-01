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
    public var fetchedAt: Date = Date()

    public init(
        id: String,
        slug: String,
        name: String,
        city: String,
        countryCode: String,
        payloadJSON: String,
        lastViewedAt: Date = Date(),
        fetchedAt: Date = Date()
    ) {
        self.id = id
        self.slug = slug
        self.name = name
        self.city = city
        self.countryCode = countryCode
        self.payloadJSON = payloadJSON
        self.lastViewedAt = lastViewedAt
        self.fetchedAt = fetchedAt
    }
}

@Model
public final class CachedAccountProfile {
    @Attribute(.unique) public var userID: String
    public var username: String
    public var displayName: String?
    public var bio: String?
    public var homeCountry: String?
    public var role: String
    public var isBanned: Bool
    public var cachedAt: Date

    public init(
        userID: String,
        username: String,
        displayName: String?,
        bio: String? = nil,
        homeCountry: String? = nil,
        role: String,
        isBanned: Bool,
        cachedAt: Date = Date()
    ) {
        self.userID = userID
        self.username = username
        self.displayName = displayName
        self.bio = bio
        self.homeCountry = homeCountry
        self.role = role
        self.isBanned = isBanned
        self.cachedAt = cachedAt
    }
}

public enum RhyviaCacheBounds {
    public static let maxCachedSongs = 500
    public static let maxCachedVenues = 50
    public static let maxCachedViewportVenues = 500
    public static let maxCachedForumThreads = 50
    public static let gamesTTLSeconds: TimeInterval = 24 * 60 * 60
    public static let songsTTLSeconds: TimeInterval = 7 * 24 * 60 * 60
    public static let viewportVenuesTTLSeconds: TimeInterval = 5 * 60
    public static let venueDetailTTLSeconds: TimeInterval = 15 * 60
    public static let forumTTLSeconds: TimeInterval = 10 * 60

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
