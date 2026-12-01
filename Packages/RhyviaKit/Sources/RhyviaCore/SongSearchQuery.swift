import Foundation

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
