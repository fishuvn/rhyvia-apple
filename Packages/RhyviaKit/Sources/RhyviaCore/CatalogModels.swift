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
