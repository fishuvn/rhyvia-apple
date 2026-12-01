import SwiftUI
import RhyviaAuth
import RhyviaCore
import RhyviaDesignSystem
import RhyviaNetworking
import RhyviaPersistence

public enum TopLevelDestination: String, CaseIterable, Identifiable, Sendable {
    case map
    case games
    case songs
    case community
    case profile

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .map: "Map"
        case .games: "Games"
        case .songs: "Songs"
        case .community: "Community"
        case .profile: "Profile"
        }
    }

    public var symbolName: String {
        switch self {
        case .map: "map"
        case .games: "gamecontroller"
        case .songs: "music.note.list"
        case .community: "bubble.left.and.bubble.right"
        case .profile: "person.crop.circle"
        }
    }

    public var milestoneTarget: String {
        switch self {
        case .map: "M3"
        case .games, .songs: "M2"
        case .community, .profile: "M5"
        }
    }
}

/// Adaptive iPhone (`TabView`) and iPad (`NavigationSplitView`) root shell.
/// M2 wires Games Directory and Song & Chart DB; M3 wires Cabinet-Aware Venue Discovery; M5–M6 remain placeholders.
public struct AdaptiveRootView<MapCanvas: View>: View {
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @State private var selectedDestination: TopLevelDestination = .map
    @State private var catalogStore: CatalogFeatureStore
    @State private var venueStore: VenueDiscoveryStore
    @State private var notificationsStore: NotificationsStore
    @State private var contributionsStore: VenueContributionsStore
    private let environment: RhyviaEnvironment
    private let pushActor: PushTokenLifecycleActor?
    private let currentSession: () -> StoredAuthSession?
    private let mapCanvas: (VenueMapCanvasProps) -> MapCanvas

    public init(
        environment: RhyviaEnvironment,
        catalogRepository: (any CatalogRepositoryProtocol)? = nil,
        venueRepository: (any VenueRepositoryProtocol)? = nil,
        locationProvider: (any OneShotLocationProviding)? = nil,
        notificationRemote: (any NotificationRemoteDataSource)? = nil,
        contributionRemote: (any ContributionRemoteDataSource)? = nil,
        pushActor: PushTokenLifecycleActor? = nil,
        currentSession: @escaping () -> StoredAuthSession? = { nil },
        @ViewBuilder mapCanvas: @escaping (VenueMapCanvasProps) -> MapCanvas
    ) {
        self.environment = environment
        self.pushActor = pushActor
        self.currentSession = currentSession
        self.mapCanvas = mapCanvas

        let sharedStore = Self.makeSharedCacheStore()
        let resolvedCatalogRepo: any CatalogRepositoryProtocol = catalogRepository ?? DefaultCatalogRepository(
            remote: CatalogAPIClient(environment: environment, appVersion: "0.4.0"),
            cache: sharedStore ?? EphemeralCatalogCache(),
            environment: environment
        )
        let resolvedVenueRepo: any VenueRepositoryProtocol = venueRepository ?? DefaultVenueRepository(
            remote: VenueAPIClient(environment: environment, appVersion: "0.4.0"),
            cache: sharedStore ?? EphemeralVenueCache()
        )
        let resolvedLocation = locationProvider ?? CoreLocationOneShotProvider()
        let resolvedNotificationRemote: any NotificationRemoteDataSource = notificationRemote
            ?? NotificationAPIClient(environment: environment, appVersion: "0.4.0")
        let resolvedContributionRemote: any ContributionRemoteDataSource = contributionRemote
            ?? ContributionAPIClient(environment: environment, appVersion: "0.4.0")

        _catalogStore = State(initialValue: CatalogFeatureStore(repository: resolvedCatalogRepo))
        _venueStore = State(
            initialValue: VenueDiscoveryStore(
                repository: resolvedVenueRepo,
                locationProvider: resolvedLocation
            )
        )
        _notificationsStore = State(initialValue: NotificationsStore(remote: resolvedNotificationRemote))
        _contributionsStore = State(initialValue: VenueContributionsStore(remote: resolvedContributionRemote))
    }

    public var body: some View {
        Group {
            #if os(iOS)
            if sizeClass == .regular {
                iPadSplitShell
            } else {
                iPhoneTabShell
            }
            #else
            iPadSplitShell
            #endif
        }
        .tint(RhyviaColor.terracotta)
        .task {
            if catalogStore.allGames.isEmpty {
                await catalogStore.loadGames(forceRefresh: false)
            }
        }
    }

    private var iPhoneTabShell: some View {
        TabView(selection: $selectedDestination) {
            ForEach(TopLevelDestination.allCases) { destination in
                NavigationStack {
                    destinationContent(for: destination)
                }
                .tabItem {
                    Label(destination.title, systemImage: destination.symbolName)
                }
                .tag(destination)
            }
        }
    }

    private var splitSelection: Binding<TopLevelDestination?> {
        Binding(
            get: { selectedDestination },
            set: { newValue in
                if let newValue {
                    selectedDestination = newValue
                }
            }
        )
    }

    private var iPadSplitShell: some View {
        NavigationSplitView {
            List(TopLevelDestination.allCases, selection: splitSelection) { destination in
                NavigationLink(value: destination) {
                    Label(destination.title, systemImage: destination.symbolName)
                }
            }
            .navigationTitle("RHYVIA")
        } detail: {
            NavigationStack {
                destinationContent(for: selectedDestination)
            }
        }
        .navigationSplitViewStyle(.balanced)
    }

    @ViewBuilder
    private func destinationContent(for destination: TopLevelDestination) -> some View {
        switch destination {
        case .map:
            VenueDiscoveryView(
                store: venueStore,
                games: catalogStore.allGames.isEmpty ? CanonicalGamesCatalog.defaultGames : catalogStore.allGames,
                mapCanvas: mapCanvas
            )
        case .games:
            GamesDirectoryView(store: catalogStore) { game in
                selectedDestination = .songs
                Task { await catalogStore.openGameSongs(slug: game.slug) }
            }
        case .songs:
            SongsBrowserView(store: catalogStore)
        case .profile:
            ProfileHubView(
                notificationsStore: notificationsStore,
                contributionsStore: contributionsStore,
                pushActor: pushActor,
                currentSession: currentSession,
                onOpenDeepLink: handleDeepLink
            )
        case .community:
            DestinationFoundationView(destination: destination, environment: environment)
        }
    }

    private func handleDeepLink(_ deepLink: RhyviaDeepLink) {
        switch deepLink {
        case .map:
            selectedDestination = .map
        case .venueDetail(let slug):
            selectedDestination = .map
            venueStore.openVenueDetail(slug: slug, forceRefresh: false)
        case .songs:
            selectedDestination = .songs
        case .forumThread:
            selectedDestination = .community
        case .profile:
            selectedDestination = .profile
        }
    }

    private static func makeSharedCacheStore() -> RhyviaCacheStore? {
        if let container = try? RhyviaCacheStore.makeContainer(inMemory: false) {
            return RhyviaCacheStore(modelContainer: container)
        }
        if let fallback = try? RhyviaCacheStore.makeContainer(inMemory: true) {
            return RhyviaCacheStore(modelContainer: fallback)
        }
        return nil
    }
}

public extension AdaptiveRootView where MapCanvas == VenueMapFallbackCanvas {
    init(
        environment: RhyviaEnvironment,
        catalogRepository: (any CatalogRepositoryProtocol)? = nil,
        venueRepository: (any VenueRepositoryProtocol)? = nil,
        locationProvider: (any OneShotLocationProviding)? = nil
    ) {
        self.init(
            environment: environment,
            catalogRepository: catalogRepository,
            venueRepository: venueRepository,
            locationProvider: locationProvider
        ) { props in
            VenueMapFallbackCanvas(props: props)
        }
    }
}

private struct DestinationFoundationView: View {
    let destination: TopLevelDestination
    let environment: RhyviaEnvironment

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StatusPill(
                label: "M1 Foundation · \(destination.milestoneTarget) Feature Target",
                tone: .healthy
            )
            Text("Environment: \(environment.name) (\(environment.webOrigin))")
                .font(.footnote.monospaced())
                .foregroundStyle(.secondary)
            Text("Full \(destination.title) flows are intentionally scheduled for \(destination.milestoneTarget).")
                .font(.body)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .navigationTitle("RHYVIA · \(destination.title)")
    }
}

private actor EphemeralCatalogCache: CatalogCacheProtocol {
    func readGames(now: Date) -> CachedGamesSnapshot {
        CachedGamesSnapshot(games: [], cachedAt: nil, isStale: true)
    }

    func saveGames(_ games: [Game], fetchedAt: Date, cachedAt: Date) -> Bool { false }
    func upsertSongs(_ songs: [Song], accessedAt: Date, fetchedAt: Date) {}
    func touchSong(id: String, accessedAt: Date) {}
    func readSong(id: String) -> Song? { nil }
    func queryCachedSongs(_ query: SongSearchQuery) -> SongSearchResponse { SongSearchResponse() }
    func songCount() -> Int { 0 }
    func chartCount() -> Int { 0 }
}

private actor EphemeralVenueCache: VenueCacheProtocol {
    func upsertViewportVenues(_ venues: [VenueSummary], fetchedAt: Date, accessedAt: Date) {}
    func readViewportVenues(bounds: ViewportBounds, now: Date) -> CachedVenueListSnapshot {
        CachedVenueListSnapshot(venues: [], fetchedAt: nil, isStale: true)
    }
    func readNearbyCachedVenues(lat: Double, lng: Double, radiusKm: Double, now: Date) -> CachedVenueListSnapshot {
        CachedVenueListSnapshot(venues: [], fetchedAt: nil, isStale: true)
    }
    func saveRecentVenueDetail(_ detail: PublicVenueDetailResponse, fetchedAt: Date, viewedAt: Date) {}
    func readRecentVenueDetail(slug: String, now: Date) -> CachedVenueDetailSnapshot? { nil }
    func viewportVenueCount() -> Int { 0 }
    func recentVenueCount() -> Int { 0 }
}
