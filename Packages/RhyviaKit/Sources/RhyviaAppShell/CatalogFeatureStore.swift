import Foundation
import Observation
import RhyviaCore

public struct SongFilterUpdate: Equatable, Sendable {
    public let gameSlug: String?
    public let genre: String?
    public let difficulty: String?
    public let minLevel: Double?
    public let maxLevel: Double?
    public let version: String?
    public let sort: SongSortOption

    public init(
        gameSlug: String? = nil,
        genre: String? = nil,
        difficulty: String? = nil,
        minLevel: Double? = nil,
        maxLevel: Double? = nil,
        version: String? = nil,
        sort: SongSortOption = .releaseDateDesc
    ) {
        self.gameSlug = gameSlug
        self.genre = genre
        self.difficulty = difficulty
        self.minLevel = minLevel
        self.maxLevel = maxLevel
        self.version = version
        self.sort = sort
    }
}

public enum GamesLoadState: Equatable, Sendable {
    case loading
    case content(games: [Game], isOfflineFallback: Bool, isStale: Bool, notice: String?)
    case empty(query: String)
    case error(AppError)
}

public enum SongsLoadState: Equatable, Sendable {
    case loading
    case content(
        songs: [Song],
        totalCount: Int,
        page: Int,
        totalPages: Int,
        isOfflineFallback: Bool,
        isStale: Bool,
        notice: String?
    )
    case empty(hasActiveFilters: Bool)
    case error(AppError)
}

@MainActor
@Observable
public final class CatalogFeatureStore {
    public var gameSearchText = ""
    public private(set) var allGames: [Game] = []
    public private(set) var gamesState: GamesLoadState = .loading

    public var songQuery = SongSearchQuery(includeFacets: true)
    public private(set) var facets = SongFacets()
    public private(set) var songsState: SongsLoadState = .loading

    public var selectedSong: Song?
    public var selectedChart: SongChart?

    private let repository: any CatalogRepositoryProtocol

    public init(repository: any CatalogRepositoryProtocol) {
        self.repository = repository
    }

    public func loadGames(forceRefresh: Bool = false) async {
        gamesState = .loading
        do {
            let result = try await repository.loadGames(forceRefresh: forceRefresh)
            switch result {
            case .live(let games):
                applyGames(games, isOffline: false, isStale: false, notice: nil)
            case .cached(let games, let isStale, let isOfflineFallback, let notice):
                applyGames(games, isOffline: isOfflineFallback, isStale: isStale, notice: notice)
            case .failure(let error):
                gamesState = .error(error)
            }
        } catch is CancellationError {
            return
        } catch {
            gamesState = .error(AppError(code: .unavailable, message: error.localizedDescription, retryable: true))
        }
    }

    public func updateGameSearch(_ text: String) {
        gameSearchText = text
        let filtered = filterGames(allGames, query: text)
        switch gamesState {
        case .content(_, let isOffline, let isStale, let notice):
            gamesState = filtered.isEmpty
                ? .empty(query: text)
                : .content(games: filtered, isOfflineFallback: isOffline, isStale: isStale, notice: notice)
        case .empty:
            gamesState = filtered.isEmpty
                ? .empty(query: text)
                : .content(games: filtered, isOfflineFallback: false, isStale: false, notice: nil)
        case .loading, .error:
            break
        }
    }

    public func openGameSongs(slug: String) async {
        let next = SongSearchQuery(
            gameSlug: slug,
            sort: songQuery.sort,
            page: 1,
            includeFacets: true
        )
        selectedSong = nil
        selectedChart = nil
        await searchSongs(next)
    }

    public func searchSongs(_ query: SongSearchQuery? = nil) async {
        let normalized = (query ?? songQuery).normalized()
        songQuery = normalized
        songsState = .loading
        do {
            let result = try await repository.searchSongs(normalized)
            switch result {
            case .live(let payload):
                applySongs(payload, isOffline: false, isStale: false, notice: nil)
            case .cached(let payload, let isStale, let isOfflineFallback, let notice):
                applySongs(payload, isOffline: isOfflineFallback, isStale: isStale, notice: notice)
            case .failure(let error):
                songsState = .error(error)
            }
        } catch is CancellationError {
            return
        } catch {
            songsState = .error(AppError(code: .unavailable, message: error.localizedDescription, retryable: true))
        }
    }

    public func updateSongFilters(_ update: SongFilterUpdate) async {
        let gameChanged = update.gameSlug != songQuery.gameSlug
        let next = SongSearchQuery(
            gameSlug: update.gameSlug,
            query: songQuery.query,
            genre: gameChanged ? nil : update.genre,
            difficulty: gameChanged ? nil : update.difficulty,
            minLevel: update.minLevel,
            maxLevel: update.maxLevel,
            version: gameChanged ? nil : update.version,
            sort: update.sort,
            page: 1,
            limit: songQuery.limit,
            includeFacets: gameChanged || facets.genres.isEmpty
        )
        await searchSongs(next)
    }

    public func clearSongFilters() async {
        await searchSongs(SongSearchQuery(includeFacets: true))
    }

    public func goToPage(_ page: Int) async {
        guard page >= 1 else { return }
        var next = songQuery
        next.page = page
        next.includeFacets = false
        await searchSongs(next)
    }

    public func openSong(_ song: Song) async {
        selectedSong = song
        selectedChart = nil
        let refreshed = await repository.openSong(song)
        if selectedSong?.id == refreshed.id {
            selectedSong = refreshed
        }
    }

    private func applyGames(_ games: [Game], isOffline: Bool, isStale: Bool, notice: String?) {
        allGames = games
        let filtered = filterGames(games, query: gameSearchText)
        gamesState = filtered.isEmpty
            ? .empty(query: gameSearchText)
            : .content(games: filtered, isOfflineFallback: isOffline, isStale: isStale, notice: notice)
    }

    private func applySongs(_ payload: SongSearchResponse, isOffline: Bool, isStale: Bool, notice: String?) {
        if let incomingFacets = payload.facets {
            facets = incomingFacets
        }
        if payload.songs.isEmpty {
            songsState = .empty(hasActiveFilters: hasActiveFilters(songQuery))
        } else {
            songsState = .content(
                songs: payload.songs,
                totalCount: payload.totalCount,
                page: payload.page,
                totalPages: payload.totalPages,
                isOfflineFallback: isOffline,
                isStale: isStale,
                notice: notice
            )
        }
    }

    private func filterGames(_ games: [Game], query: String) -> [Game] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return games }
        return games.filter { game in
            game.name.localizedCaseInsensitiveContains(trimmed)
                || game.shortName.localizedCaseInsensitiveContains(trimmed)
                || game.publisher.localizedCaseInsensitiveContains(trimmed)
                || game.slug.localizedCaseInsensitiveContains(trimmed)
        }
    }

    private func hasActiveFilters(_ query: SongSearchQuery) -> Bool {
        query.gameSlug != nil
            || query.query != nil
            || query.genre != nil
            || query.difficulty != nil
            || query.minLevel != nil
            || query.maxLevel != nil
            || query.version != nil
    }
}
