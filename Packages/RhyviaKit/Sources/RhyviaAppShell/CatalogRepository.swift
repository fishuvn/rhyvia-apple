import Foundation
import RhyviaCore
import RhyviaNetworking
import RhyviaPersistence

public enum CatalogLoadResult<Value: Sendable>: Sendable {
    case live(Value)
    case cached(value: Value, isStale: Bool, isOfflineFallback: Bool, notice: String?)
    case failure(AppError)
}

public protocol CatalogRepositoryProtocol: Sendable {
    func loadGames(forceRefresh: Bool) async throws -> CatalogLoadResult<[Game]>
    func searchSongs(_ query: SongSearchQuery) async throws -> CatalogLoadResult<SongSearchResponse>
    func openSong(_ song: Song) async -> Song
}

public struct DefaultCatalogRepository: CatalogRepositoryProtocol, Sendable {
    private let remote: any CatalogRemoteDataSource
    private let cache: any CatalogCacheProtocol
    private let environment: RhyviaEnvironment
    private let nowProvider: @Sendable () -> Date

    public init(
        remote: any CatalogRemoteDataSource,
        cache: any CatalogCacheProtocol,
        environment: RhyviaEnvironment,
        nowProvider: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.remote = remote
        self.cache = cache
        self.environment = environment
        self.nowProvider = nowProvider
    }

    public func loadGames(forceRefresh: Bool = false) async throws -> CatalogLoadResult<[Game]> {
        let now = nowProvider()
        let cached = await cache.readGames(now: now)
        if !forceRefresh, !cached.games.isEmpty, !cached.isStale {
            return .cached(value: cached.games, isStale: false, isOfflineFallback: false, notice: nil)
        }

        if !environment.isSupabaseConfigured {
            let fallback = cached.games.isEmpty ? CanonicalGamesCatalog.defaultGames : cached.games
            return .cached(
                value: fallback,
                isStale: true,
                isOfflineFallback: true,
                notice: "Showing canonical game directory while backend environment is unconfigured."
            )
        }

        let requestTime = nowProvider()
        let result = try await remote.fetchGames()
        switch result {
        case .success(let games):
            if !games.isEmpty {
                _ = try? await cache.saveGames(games, fetchedAt: requestTime, cachedAt: nowProvider())
            }
            return .live(games)
        case .failure(let error):
            if !cached.games.isEmpty {
                let notice = cached.isStale
                    ? "Offline — showing stale cached games (older than 24h)."
                    : "Offline — showing cached games."
                return .cached(
                    value: cached.games,
                    isStale: cached.isStale,
                    isOfflineFallback: true,
                    notice: notice
                )
            }
            return .failure(error)
        }
    }

    public func searchSongs(_ query: SongSearchQuery) async throws -> CatalogLoadResult<SongSearchResponse> {
        let normalized = query.normalized()
        let requestTime = nowProvider()
        let result = try await remote.searchSongs(normalized)
        switch result {
        case .success(let payload):
            if !payload.songs.isEmpty {
                try? await cache.upsertSongs(
                    payload.songs,
                    accessedAt: nowProvider(),
                    fetchedAt: requestTime
                )
            }
            return .live(payload)
        case .failure(let error):
            let offline = await cache.queryCachedSongs(normalized)
            if !offline.songs.isEmpty {
                return .cached(
                    value: offline,
                    isStale: true,
                    isOfflineFallback: true,
                    notice: "Offline — showing cached songs (\(offline.totalCount) matched locally)."
                )
            }
            return .failure(error)
        }
    }

    public func openSong(_ song: Song) async -> Song {
        try? await cache.touchSong(id: song.id, accessedAt: nowProvider())
        return await cache.readSong(id: song.id) ?? song
    }
}
