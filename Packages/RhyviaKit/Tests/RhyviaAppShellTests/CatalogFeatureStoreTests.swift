import Foundation
import Testing
import RhyviaAppShell
import RhyviaCore
import RhyviaDesignSystem
import RhyviaNetworking
import RhyviaPersistence

private actor FakeCatalogRemote: CatalogRemoteDataSource {
    var gamesResult: Result<[Game], AppError>
    var songsResult: Result<SongSearchResponse, AppError>
    private(set) var recordedQueries: [SongSearchQuery] = []

    init(
        gamesResult: Result<[Game], AppError>,
        songsResult: Result<SongSearchResponse, AppError>
    ) {
        self.gamesResult = gamesResult
        self.songsResult = songsResult
    }

    func setResults(
        games: Result<[Game], AppError>,
        songs: Result<SongSearchResponse, AppError>
    ) {
        gamesResult = games
        songsResult = songs
    }

    func fetchGames() async throws -> Result<[Game], AppError> { gamesResult }

    func searchSongs(_ query: SongSearchQuery) async throws -> Result<SongSearchResponse, AppError> {
        recordedQueries.append(query)
        return songsResult
    }
}

@Suite("CatalogFeatureStore & Accessibility")
struct CatalogFeatureStoreTests {
    private let env = RhyviaEnvironment(
        name: "staging",
        webOrigin: "https://rhyvia-staging.vercel.app",
        supabaseURL: "https://example.supabase.co",
        supabaseAnonKey: "public-anon-key",
        oauthCallbackScheme: "rhyvia-staging"
    )

    private let sampleGames = [
        Game(id: "g1", slug: "maimai-dx", name: "maimai DX", shortName: "maimai DX", publisher: "SEGA", sortOrder: 1),
        Game(
            id: "g2",
            slug: "sound-voltex",
            name: "SOUND VOLTEX",
            shortName: "SDVX",
            publisher: "KONAMI",
            sortOrder: 4
        ),
    ]

    private let sampleSong = Song(
        id: "s1",
        gameID: "g1",
        gameSlug: "maimai-dx",
        gameName: "maimai DX",
        title: "Altale",
        artist: "Sakuzyo",
        genre: "GAME & VARIETY",
        charts: [
            SongChart(
                id: "c1",
                chartType: "DX",
                difficulty: "MASTER",
                levelDisplay: "13+",
                levelValue: 13.7,
                noteDesigner: "RHYVIA",
                totalNotes: 842
            ),
        ],
        maxLevel: 13.7,
        minLevel: 13.7,
        totalCount: 1
    )

    @Test("Handles live load, game search, empty state, and game-to-songs navigation")
    @MainActor
    func handlesLiveLoadSearchAndNavigation() async throws {
        let container = try RhyviaCacheStore.makeContainer(inMemory: true)
        let cache = RhyviaCacheStore(modelContainer: container)
        let remote = FakeCatalogRemote(
            gamesResult: .success(sampleGames),
            songsResult: .success(
                SongSearchResponse(
                    songs: [sampleSong],
                    totalCount: 1,
                    page: 1,
                    limit: 24,
                    totalPages: 1,
                    facets: SongFacets(genres: ["GAME & VARIETY"], versions: ["maimai DX"])
                )
            )
        )
        let repo = DefaultCatalogRepository(remote: remote, cache: cache, environment: env)
        let store = CatalogFeatureStore(repository: repo)

        await store.loadGames()
        if case .content(let games, let isOffline, _, _) = store.gamesState {
            #expect(games.count == 2)
            #expect(isOffline == false)
        } else {
            Issue.record("Expected loaded games content")
        }

        store.updateGameSearch("konami")
        if case .content(let filtered, _, _, _) = store.gamesState {
            #expect(filtered.map(\.slug) == ["sound-voltex"])
        } else {
            Issue.record("Expected filtered games content")
        }

        store.updateGameSearch("nonexistent")
        #expect(store.gamesState == .empty(query: "nonexistent"))

        await store.openGameSongs(slug: "maimai-dx")
        #expect(store.songQuery.gameSlug == "maimai-dx")
        if case .content(let songs, _, _, _, let isOffline, _, _) = store.songsState {
            #expect(songs.count == 1)
            #expect(isOffline == false)
        } else {
            Issue.record("Expected loaded songs content")
        }
        #expect(store.facets.genres == ["GAME & VARIETY"])

        await store.openSong(sampleSong)
        #expect(store.selectedSong?.id == "s1")
        #expect(await cache.songCount() == 1)
    }

    @Test("Surfaces error on empty cache and offline stale fallback when cache is populated")
    @MainActor
    func handlesErrorAndOfflineStaleStates() async throws {
        let container = try RhyviaCacheStore.makeContainer(inMemory: true)
        let cache = RhyviaCacheStore(modelContainer: container)
        let offlineErr = AppError(code: .unavailable, message: "Offline", retryable: true)
        let remote = FakeCatalogRemote(gamesResult: .failure(offlineErr), songsResult: .failure(offlineErr))
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
        let repo = DefaultCatalogRepository(
            remote: remote,
            cache: cache,
            environment: env,
            nowProvider: { baseDate.addingTimeInterval(RhyviaCacheBounds.gamesTTLSeconds + 10) }
        )
        let store = CatalogFeatureStore(repository: repo)

        await store.loadGames(forceRefresh: true)
        await store.searchSongs()
        #expect(store.gamesState == .error(offlineErr))
        #expect(store.songsState == .error(offlineErr))

        _ = try await cache.saveGames(sampleGames, fetchedAt: baseDate, cachedAt: baseDate)
        try await cache.upsertSongs([sampleSong], accessedAt: baseDate, fetchedAt: baseDate)

        await store.loadGames(forceRefresh: true)
        await store.searchSongs()

        if case .content(let games, let isOffline, let isStale, let notice) = store.gamesState {
            #expect(games.count == 2)
            #expect(isOffline == true)
            #expect(isStale == true)
            #expect(notice?.contains("stale") == true)
        } else {
            Issue.record("Expected offline stale games fallback")
        }

        if case .content(let songs, _, _, _, let isOffline, _, _) = store.songsState {
            #expect(songs.count == 1)
            #expect(isOffline == true)
        } else {
            Issue.record("Expected offline cached songs fallback")
        }

        await store.updateSongFilters(
            SongFilterUpdate(
                gameSlug: "maimai-dx",
                genre: nil,
                difficulty: "MASTER",
                minLevel: 12.0,
                maxLevel: 14.0,
                version: nil,
                sort: .levelDesc
            )
        )
        await store.goToPage(2)
        let recorded = await remote.recordedQueries
        #expect(recorded.last?.page == 2)
        #expect(recorded.last?.sort == .levelDesc)
    }

    @Test("Provides WCAG non-color-only difficulty labels and semantic accessibility descriptions")
    func validatesAccessibilityFormatting() {
        #expect(DifficultyTier.classify("BASIC") == .entry)
        #expect(DifficultyTier.classify("ADVANCED") == .intermediate)
        #expect(DifficultyTier.classify("EXPERT") == .advanced)
        #expect(DifficultyTier.classify("MASTER") == .extreme)
        #expect(
            DifficultyBadgeFormatter.label(difficulty: "MASTER", levelDisplay: "13+", chartType: "DX")
                == "DX MASTER 13+"
        )
        #expect(
            DifficultyBadgeFormatter.label(difficulty: "EXPERT", levelDisplay: "12", chartType: "STD")
                == "EXPERT 12"
        )
        #expect(
            DifficultyBadgeFormatter.accessibilityLabel(difficulty: "MASTER", levelDisplay: "13+", chartType: "DX")
                == "MASTER DX chart, level 13+"
        )
    }
}
