import Foundation

public struct Game: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let slug: String
    public let name: String
    public let shortName: String
    public let publisher: String
    public let accentColor: String?
    public let isActive: Bool
    public let sortOrder: Int
    public let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case slug
        case name
        case shortName = "short_name"
        case publisher
        case accentColor = "accent_color"
        case isActive = "is_active"
        case sortOrder = "sort_order"
        case createdAt = "created_at"
    }

    public init(
        id: String,
        slug: String,
        name: String,
        shortName: String,
        publisher: String,
        accentColor: String? = nil,
        isActive: Bool = true,
        sortOrder: Int = 0,
        createdAt: String? = nil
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
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.slug = try container.decode(String.self, forKey: .slug)
        self.name = try container.decode(String.self, forKey: .name)
        self.shortName = try container.decode(String.self, forKey: .shortName)
        self.publisher = try container.decode(String.self, forKey: .publisher)
        self.accentColor = try container.decodeIfPresent(String.self, forKey: .accentColor)
        self.isActive = try container.decodeIfPresent(Bool.self, forKey: .isActive) ?? true
        self.sortOrder = try container.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
        self.createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt)
    }
}

public struct SongChart: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let chartType: String
    public let difficulty: String
    public let levelDisplay: String
    public let levelValue: Double?
    public let noteDesigner: String?
    public let totalNotes: Int?
    public let youtubeURL: String?

    enum CodingKeys: String, CodingKey {
        case id
        case chartType = "chart_type"
        case difficulty
        case levelDisplay = "level_display"
        case levelValue = "level_value"
        case noteDesigner = "note_designer"
        case totalNotes = "total_notes"
        case youtubeURL = "youtube_url"
    }

    public init(
        id: String,
        chartType: String = "STD",
        difficulty: String,
        levelDisplay: String,
        levelValue: Double? = nil,
        noteDesigner: String? = nil,
        totalNotes: Int? = nil,
        youtubeURL: String? = nil
    ) {
        self.id = id
        self.chartType = chartType
        self.difficulty = difficulty
        self.levelDisplay = levelDisplay
        self.levelValue = levelValue
        self.noteDesigner = noteDesigner
        self.totalNotes = totalNotes
        self.youtubeURL = youtubeURL
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.chartType = try container.decodeIfPresent(String.self, forKey: .chartType) ?? "STD"
        self.difficulty = try container.decode(String.self, forKey: .difficulty)
        self.levelDisplay = try container.decode(String.self, forKey: .levelDisplay)
        self.levelValue = try container.decodeIfPresent(Double.self, forKey: .levelValue)
        self.noteDesigner = try container.decodeIfPresent(String.self, forKey: .noteDesigner)
        self.totalNotes = try container.decodeIfPresent(Int.self, forKey: .totalNotes)
        self.youtubeURL = try container.decodeIfPresent(String.self, forKey: .youtubeURL)
    }
}

public struct Song: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let gameID: String
    public let gameSlug: String
    public let gameName: String
    public let externalID: String?
    public let title: String
    public let artist: String
    public let genre: String
    public let bpmText: String?
    public let versionAdded: String?
    public let releaseDate: String?
    public let jacketURL: String?
    public let youtubeURL: String?
    public let isLocked: Bool
    public let charts: [SongChart]
    public let maxLevel: Double?
    public let minLevel: Double?
    public let totalCount: Int

    enum CodingKeys: String, CodingKey {
        case id
        case gameID = "game_id"
        case gameSlug = "game_slug"
        case gameName = "game_name"
        case externalID = "external_id"
        case title
        case artist
        case genre
        case bpmText = "bpm_text"
        case versionAdded = "version_added"
        case releaseDate = "release_date"
        case jacketURL = "jacket_url"
        case youtubeURL = "youtube_url"
        case isLocked = "is_locked"
        case charts
        case maxLevel = "max_level"
        case minLevel = "min_level"
        case totalCount = "total_count"
    }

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
        charts: [SongChart] = [],
        maxLevel: Double? = nil,
        minLevel: Double? = nil,
        totalCount: Int = 0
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
        self.charts = charts
        self.maxLevel = maxLevel
        self.minLevel = minLevel
        self.totalCount = totalCount
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.gameID = try container.decode(String.self, forKey: .gameID)
        self.gameSlug = try container.decode(String.self, forKey: .gameSlug)
        self.gameName = try container.decode(String.self, forKey: .gameName)
        self.externalID = try container.decodeIfPresent(String.self, forKey: .externalID)
        self.title = try container.decode(String.self, forKey: .title)
        self.artist = try container.decode(String.self, forKey: .artist)
        self.genre = try container.decodeIfPresent(String.self, forKey: .genre) ?? ""
        self.bpmText = try container.decodeIfPresent(String.self, forKey: .bpmText)
        self.versionAdded = try container.decodeIfPresent(String.self, forKey: .versionAdded)
        self.releaseDate = try container.decodeIfPresent(String.self, forKey: .releaseDate)
        self.jacketURL = try container.decodeIfPresent(String.self, forKey: .jacketURL)
        self.youtubeURL = try container.decodeIfPresent(String.self, forKey: .youtubeURL)
        self.isLocked = try container.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
        self.charts = try container.decodeIfPresent([SongChart].self, forKey: .charts) ?? []
        self.maxLevel = try container.decodeIfPresent(Double.self, forKey: .maxLevel)
        self.minLevel = try container.decodeIfPresent(Double.self, forKey: .minLevel)
        self.totalCount = try container.decodeIfPresent(Int.self, forKey: .totalCount) ?? 0
    }
}

public struct SongFacets: Codable, Equatable, Sendable {
    public let genres: [String]
    public let versions: [String]

    public init(genres: [String] = [], versions: [String] = []) {
        self.genres = genres
        self.versions = versions
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.genres = try container.decodeIfPresent([String].self, forKey: .genres) ?? []
        self.versions = try container.decodeIfPresent([String].self, forKey: .versions) ?? []
    }
}

public struct SongSearchResponse: Codable, Equatable, Sendable {
    public let songs: [Song]
    public let totalCount: Int
    public let page: Int
    public let limit: Int
    public let totalPages: Int
    public let configured: Bool
    public let facets: SongFacets?
    public let error: String?

    public init(
        songs: [Song] = [],
        totalCount: Int = 0,
        page: Int = 1,
        limit: Int = SongSearchQuery.defaultLimit,
        totalPages: Int = 0,
        configured: Bool = true,
        facets: SongFacets? = nil,
        error: String? = nil
    ) {
        self.songs = songs
        self.totalCount = totalCount
        self.page = page
        self.limit = limit
        self.totalPages = totalPages
        self.configured = configured
        self.facets = facets
        self.error = error
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.songs = try container.decodeIfPresent([Song].self, forKey: .songs) ?? []
        self.totalCount = try container.decodeIfPresent(Int.self, forKey: .totalCount) ?? 0
        self.page = try container.decodeIfPresent(Int.self, forKey: .page) ?? 1
        self.limit = try container.decodeIfPresent(Int.self, forKey: .limit) ?? SongSearchQuery.defaultLimit
        self.totalPages = try container.decodeIfPresent(Int.self, forKey: .totalPages) ?? 0
        self.configured = try container.decodeIfPresent(Bool.self, forKey: .configured) ?? true
        self.facets = try container.decodeIfPresent(SongFacets.self, forKey: .facets)
        self.error = try container.decodeIfPresent(String.self, forKey: .error)
    }
}

public struct APIErrorEnvelope: Codable, Equatable, Sendable {
    public let error: String?
    public let message: String?
    public let retryable: Bool?
}

public enum SongSortOption: String, CaseIterable, Codable, Equatable, Hashable, Identifiable, Sendable {
    case releaseDateDesc = "release_date_desc"
    case levelDesc = "level_desc"
    case levelAsc = "level_asc"
    case titleAsc = "title_asc"

    public var id: String { rawValue }

    public var displayLabel: String {
        switch self {
        case .releaseDateDesc: "Newest"
        case .levelDesc: "Level High–Low"
        case .levelAsc: "Level Low–High"
        case .titleAsc: "Title A–Z"
        }
    }

    public static func fromWireValue(_ raw: String?) -> SongSortOption {
        guard let normalized = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              let match = SongSortOption(rawValue: normalized) else {
            return .releaseDateDesc
        }
        return match
    }
}

public struct SongSearchQuery: Equatable, Hashable, Sendable {
    public static let defaultLimit = 24
    public static let maxLimit = 100
    public static let maxPage = 10_000
    public static let maxLevel = 50.0
    public static let maxQueryLength = 120
    public static let maxFacetLength = 100
    public static let maxDifficultyLength = 32
    public static let maxSlugLength = 64

    public var gameSlug: String?
    public var query: String?
    public var genre: String?
    public var difficulty: String?
    public var minLevel: Double?
    public var maxLevel: Double?
    public var version: String?
    public var sort: SongSortOption
    public var page: Int
    public var limit: Int
    public var includeFacets: Bool

    public init(
        gameSlug: String? = nil,
        query: String? = nil,
        genre: String? = nil,
        difficulty: String? = nil,
        minLevel: Double? = nil,
        maxLevel: Double? = nil,
        version: String? = nil,
        sort: SongSortOption = .releaseDateDesc,
        page: Int = 1,
        limit: Int = SongSearchQuery.defaultLimit,
        includeFacets: Bool = false
    ) {
        self.gameSlug = gameSlug
        self.query = query
        self.genre = genre
        self.difficulty = difficulty
        self.minLevel = minLevel
        self.maxLevel = maxLevel
        self.version = version
        self.sort = sort
        self.page = page
        self.limit = limit
        self.includeFacets = includeFacets
    }

    public func normalized() -> SongSearchQuery {
        let cleanSlug = sanitizeSlug(gameSlug)
        let cleanQuery = sanitizeText(query, maxLength: Self.maxQueryLength)
        let cleanGenre = sanitizeText(genre, maxLength: Self.maxFacetLength)
        let cleanDifficulty = sanitizeText(difficulty, maxLength: Self.maxDifficultyLength)?.uppercased()
        let cleanVersion = sanitizeText(version, maxLength: Self.maxFacetLength)

        var cleanMin = sanitizeLevel(minLevel)
        var cleanMax = sanitizeLevel(maxLevel)
        if let minVal = cleanMin, let maxVal = cleanMax, minVal > maxVal {
            cleanMin = maxVal
            cleanMax = minVal
        }

        return SongSearchQuery(
            gameSlug: cleanSlug,
            query: cleanQuery,
            genre: cleanGenre,
            difficulty: cleanDifficulty,
            minLevel: cleanMin,
            maxLevel: cleanMax,
            version: cleanVersion,
            sort: sort,
            page: min(max(page, 1), Self.maxPage),
            limit: min(max(limit, 1), Self.maxLimit),
            includeFacets: includeFacets
        )
    }

    private func sanitizeText(_ raw: String?, maxLength: Int) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return String(trimmed.prefix(maxLength))
    }

    private func sanitizeSlug(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !trimmed.isEmpty,
              trimmed.count <= Self.maxSlugLength else {
            return nil
        }
        let pattern = "^[a-z0-9]+(?:-[a-z0-9]+)*$"
        guard trimmed.range(of: pattern, options: .regularExpression) != nil else {
            return nil
        }
        return trimmed
    }

    private func sanitizeLevel(_ raw: Double?) -> Double? {
        guard let value = raw, value.isFinite else { return nil }
        let clamped = min(max(value, 0.0), Self.maxLevel)
        return (clamped * 10.0).rounded() / 10.0
    }
}

public struct GamePresetMetadata: Equatable, Sendable {
    public let slug: String
    public let levelScale: String
    public let chartTypes: [String]
    public let difficulties: [String]

    public init(slug: String, levelScale: String, chartTypes: [String], difficulties: [String]) {
        self.slug = slug
        self.levelScale = levelScale
        self.chartTypes = chartTypes
        self.difficulties = difficulties
    }
}

/// Fallback display catalog matching maimap/lib/data/games-catalog.ts & game-presets.ts.
/// Used strictly for unconfigured/offline display scaffolding; never fabricates songs or charts.
public enum CanonicalGamesCatalog {
    public static let defaultGames: [Game] = [
        Game(id: "canonical-maimai-dx", slug: "maimai-dx", name: "maimai DX", shortName: "maimai DX",
             publisher: "SEGA", accentColor: "#38BDF8", sortOrder: 1),
        Game(id: "canonical-chunithm", slug: "chunithm", name: "CHUNITHM", shortName: "CHUNITHM",
             publisher: "SEGA", accentColor: "#FACC15", sortOrder: 2),
        Game(id: "canonical-ongeki", slug: "ongeki", name: "O.N.G.E.K.I.", shortName: "O.N.G.E.K.I.",
             publisher: "SEGA", accentColor: "#F472B6", sortOrder: 3),
        Game(id: "canonical-sound-voltex", slug: "sound-voltex", name: "SOUND VOLTEX", shortName: "SDVX",
             publisher: "KONAMI", accentColor: "#EC4899", sortOrder: 4),
        Game(id: "canonical-ddr", slug: "ddr", name: "DanceDanceRevolution", shortName: "DDR",
             publisher: "KONAMI", accentColor: "#22C55E", sortOrder: 5),
        Game(id: "canonical-beatmania-iidx", slug: "beatmania-iidx", name: "beatmania IIDX", shortName: "IIDX",
             publisher: "KONAMI", accentColor: "#6366F1", sortOrder: 6),
        Game(id: "canonical-taiko-no-tatsujin", slug: "taiko-no-tatsujin", name: "Taiko no Tatsujin",
             shortName: "Taiko", publisher: "Bandai Namco", accentColor: "#EF4444", sortOrder: 7),
        Game(id: "canonical-pump-it-up", slug: "pump-it-up", name: "Pump It Up", shortName: "PIU",
             publisher: "Andamiro", accentColor: "#F97316", sortOrder: 8),
        Game(id: "canonical-wacca", slug: "wacca", name: "WACCA", shortName: "WACCA",
             publisher: "Marvelous", accentColor: "#A855F7", sortOrder: 9),
        Game(id: "canonical-jubeat", slug: "jubeat", name: "jubeat", shortName: "jubeat",
             publisher: "KONAMI", accentColor: "#14B8A6", sortOrder: 10),
        Game(id: "canonical-popn-music", slug: "popn-music", name: "pop'n music", shortName: "pop'n",
             publisher: "KONAMI", accentColor: "#F59E0B", sortOrder: 11),
        Game(id: "canonical-gitadora", slug: "gitadora", name: "GITADORA", shortName: "GITADORA",
             publisher: "KONAMI", accentColor: "#8B5CF6", sortOrder: 12),
        Game(id: "canonical-groove-coaster", slug: "groove-coaster", name: "GROOVE COASTER",
             shortName: "Groove Coaster", publisher: "TAITO", accentColor: "#06B6D4", sortOrder: 13),
        Game(id: "canonical-dancerush-stardom", slug: "dancerush-stardom", name: "DANCERUSH STARDOM",
             shortName: "DANCERUSH", publisher: "KONAMI", accentColor: "#EC4899", sortOrder: 14),
    ]

    private static let defaultPreset = GamePresetMetadata(
        slug: "default",
        levelScale: "1–15",
        chartTypes: ["STD"],
        difficulties: ["EASY", "NORMAL", "HARD", "EXPERT", "MASTER"]
    )

    private static let presetsBySlug: [String: GamePresetMetadata] = Dictionary(
        uniqueKeysWithValues: [
            GamePresetMetadata(slug: "maimai-dx", levelScale: "1–15 (with +)", chartTypes: ["DX", "STD"],
                               difficulties: ["BASIC", "ADVANCED", "EXPERT", "MASTER", "RE:MASTER"]),
            GamePresetMetadata(slug: "chunithm", levelScale: "1–15+", chartTypes: ["STD", "WE"],
                               difficulties: ["BASIC", "ADVANCED", "EXPERT", "MASTER", "ULTIMA"]),
            GamePresetMetadata(slug: "ongeki", levelScale: "1–15+", chartTypes: ["STD"],
                               difficulties: ["BASIC", "ADVANCED", "EXPERT", "MASTER", "LUNATIC"]),
            GamePresetMetadata(slug: "sound-voltex", levelScale: "1–20", chartTypes: ["STD"],
                               difficulties: ["NOV", "ADV", "EXH", "MXM", "INF", "GRV", "HVN", "VVD", "XCD", "ULT"]),
            GamePresetMetadata(slug: "ddr", levelScale: "1–20", chartTypes: ["SP", "DP"],
                               difficulties: ["BEGINNER", "BASIC", "DIFFICULT", "EXPERT", "CHALLENGE"]),
            GamePresetMetadata(slug: "beatmania-iidx", levelScale: "☆1–☆12", chartTypes: ["SP", "DP"],
                               difficulties: ["BEGINNER", "NORMAL", "HYPER", "ANOTHER", "LEGGENDARIA"]),
            GamePresetMetadata(slug: "taiko-no-tatsujin", levelScale: "★1–★10", chartTypes: ["STD", "URA"],
                               difficulties: ["KANTAN", "FUTSUU", "MUZUKASHII", "ONI", "URA"]),
            GamePresetMetadata(slug: "pump-it-up", levelScale: "1–28", chartTypes: ["SINGLE", "DOUBLE", "CO-OP"],
                               difficulties: ["S16", "S20", "D18", "D22", "CO-OP"]),
            GamePresetMetadata(slug: "wacca", levelScale: "1–15 (with +)", chartTypes: ["STD"],
                               difficulties: ["NORMAL", "HARD", "EXPERT", "INFERNO"]),
            GamePresetMetadata(slug: "jubeat", levelScale: "1–10.9", chartTypes: ["STD", "HARD"],
                               difficulties: ["BASIC", "ADVANCED", "EXTREME"]),
            GamePresetMetadata(slug: "popn-music", levelScale: "1–50", chartTypes: ["STD"],
                               difficulties: ["EASY", "NORMAL", "HYPER", "EX"]),
            GamePresetMetadata(slug: "gitadora", levelScale: "1.00–9.99", chartTypes: ["GUITAR", "BASS", "DRUM"],
                               difficulties: ["BASIC", "ADVANCED", "EXTREME", "MASTER"]),
            GamePresetMetadata(slug: "groove-coaster", levelScale: "1–15", chartTypes: ["STD"],
                               difficulties: ["SIMPLE", "NORMAL", "HARD", "EXTRA"]),
            GamePresetMetadata(slug: "dancerush-stardom", levelScale: "1–10", chartTypes: ["STD"],
                               difficulties: ["SIMPLE", "NORMAL"]),
        ].map { ($0.slug, $0) }
    )

    public static func preset(for slug: String?) -> GamePresetMetadata {
        guard let normalized = slug?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              let preset = presetsBySlug[normalized] else {
            return defaultPreset
        }
        return preset
    }
}
