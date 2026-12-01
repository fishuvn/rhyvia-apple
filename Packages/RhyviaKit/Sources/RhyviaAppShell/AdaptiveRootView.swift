import SwiftUI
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
/// M2 wires Games Directory and Song & Chart DB; M3–M6 keep clean milestone placeholders.
public struct AdaptiveRootView: View {
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @State private var selectedDestination: TopLevelDestination = .games
    @State private var catalogStore: CatalogFeatureStore
    private let environment: RhyviaEnvironment

    public init(
        environment: RhyviaEnvironment,
        catalogRepository: (any CatalogRepositoryProtocol)? = nil
    ) {
        self.environment = environment
        let resolvedRepo: any CatalogRepositoryProtocol
        if let catalogRepository {
            resolvedRepo = catalogRepository
        } else {
            let apiClient = CatalogAPIClient(environment: environment, appVersion: "0.2.0")
            let cache: any CatalogCacheProtocol
            if let container = try? RhyviaCacheStore.makeContainer(inMemory: false) {
                cache = RhyviaCacheStore(modelContainer: container)
            } else if let fallback = try? RhyviaCacheStore.makeContainer(inMemory: true) {
                cache = RhyviaCacheStore(modelContainer: fallback)
            } else {
                cache = EphemeralCatalogCache()
            }
            resolvedRepo = DefaultCatalogRepository(remote: apiClient, cache: cache, environment: environment)
        }
        _catalogStore = State(initialValue: CatalogFeatureStore(repository: resolvedRepo))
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
        case .games:
            GamesDirectoryView(store: catalogStore) { game in
                selectedDestination = .songs
                Task { await catalogStore.openGameSongs(slug: game.slug) }
            }
        case .songs:
            SongsBrowserView(store: catalogStore)
        case .map, .community, .profile:
            DestinationFoundationView(destination: destination, environment: environment)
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
