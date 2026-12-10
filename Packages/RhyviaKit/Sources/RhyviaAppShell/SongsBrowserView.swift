import SwiftUI
import RhyviaCore
import RhyviaDesignSystem

private enum SongsSheetRoute: Identifiable {
    case filters
    case chart(song: Song, chart: SongChart)

    var id: String {
        switch self {
        case .filters: "filters"
        case .chart(let song, let chart): "chart-\(song.id)-\(chart.id)"
        }
    }
}

public struct SongsBrowserView: View {
    private let store: CatalogFeatureStore
    @State private var searchDraft = ""
    @State private var activeSheet: SongsSheetRoute?
    @State private var showGamesDirectory = false

    public init(store: CatalogFeatureStore) {
        self.store = store
    }

    public var body: some View {
        VStack(spacing: 0) {
            sortAndFilterBar
            Divider()
            contentBody
        }
        .navigationTitle("Songs")
        .searchable(text: $searchDraft, prompt: "Search songs, artists, or genres")
        .navigationDestination(isPresented: $showGamesDirectory) {
            GamesDirectoryView(store: store) { game in
                showGamesDirectory = false
                Task { await store.openGameSongs(slug: game.slug) }
            }
        }
        .onSubmit(of: .search) {
            var next = store.songQuery
            next.query = searchDraft
            next.page = 1
            Task { await store.searchSongs(next) }
        }
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    activeSheet = .filters
                } label: {
                    Label("Filters", systemImage: "line.3.horizontal.decrease.circle")
                }
                .accessibilityLabel("Open song filters")
            }
        }
        .sheet(item: $activeSheet) { route in
            switch route {
            case .filters:
                SongFiltersSheet(store: store)
            case .chart(let song, let chart):
                ChartDetailSheet(song: song, chart: chart)
            }
        }
        .task {
            searchDraft = store.songQuery.query ?? ""
            if case .loading = store.songsState {
                await store.searchSongs()
            }
        }
    }

    private var sortAndFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                browseGamesChip
                ForEach(SongSortOption.allCases) { option in
                    sortOptionChip(option)
                }
                if let gameSlug = store.songQuery.gameSlug {
                    StatusPill(label: "Game: \(gameSlug)", tone: .healthy)
                }
                if let difficulty = store.songQuery.difficulty {
                    StatusPill(label: "Diff: \(difficulty)", tone: .healthy)
                }
                if store.songQuery.gameSlug != nil || store.songQuery.difficulty != nil
                    || store.songQuery.genre != nil || store.songQuery.version != nil
                    || store.songQuery.minLevel != nil || store.songQuery.maxLevel != nil {
                    Button("Reset") {
                        searchDraft = ""
                        Task { await store.clearSongFilters() }
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private var browseGamesChip: some View {
        Button {
            showGamesDirectory = true
        } label: {
            Label("Browse Games", systemImage: "gamecontroller")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RhyviaColor.terracotta.opacity(0.16), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Browse Games")
    }

    private func sortOptionChip(_ option: SongSortOption) -> some View {
        let selected = store.songQuery.sort == option
        return Button {
            Task {
                await store.updateSongFilters(
                    SongFilterUpdate(
                        gameSlug: store.songQuery.gameSlug,
                        genre: store.songQuery.genre,
                        difficulty: store.songQuery.difficulty,
                        minLevel: store.songQuery.minLevel,
                        maxLevel: store.songQuery.maxLevel,
                        version: store.songQuery.version,
                        sort: option
                    )
                )
            }
        } label: {
            Text(option.displayLabel)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    selected ? RhyviaColor.terracotta.opacity(0.2) : Color.secondary.opacity(0.1),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private var contentBody: some View {
        switch store.songsState {
        case .loading:
            ProgressView("Loading song catalog…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .error(let error):
            CatalogErrorView(message: error.message) {
                Task { await store.searchSongs() }
            }
        case .empty(let hasActiveFilters):
            CatalogEmptyView(
                title: "No songs found",
                detail: hasActiveFilters
                    ? "Try clearing or broadening your search filters."
                    : "No songs are currently available in this catalog.",
                actionTitle: hasActiveFilters ? "Clear Filters" : "Retry"
            ) {
                if hasActiveFilters {
                    searchDraft = ""
                    Task { await store.clearSongFilters() }
                } else {
                    Task { await store.searchSongs() }
                }
            }
        case .content(
            let songs,
            let totalCount,
            let page,
            let totalPages,
            let isOfflineFallback,
            let isStale,
            let notice
        ):
            List {
                if isOfflineFallback || isStale {
                    StatusPill(
                        label: notice ?? "Offline — showing cached songs",
                        tone: .warning
                    )
                    .listRowSeparator(.hidden)
                }

                ForEach(songs) { song in
                    NavigationLink {
                        SongDetailView(song: song, store: store) { chart in
                            activeSheet = .chart(song: song, chart: chart)
                        }
                    } label: {
                        SongRowContent(song: song)
                    }
                }

                if totalPages > 1 {
                    HStack {
                        Button("Previous") {
                            Task { await store.goToPage(page - 1) }
                        }
                        .disabled(page <= 1)
                        Spacer()
                        Text("Page \(page) / \(totalPages) (\(totalCount))")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Next") {
                            Task { await store.goToPage(page + 1) }
                        }
                        .disabled(page >= totalPages)
                    }
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.plain)
        }
    }
}

private struct SongRowContent: View {
    let song: Song

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(song.title)
                    .font(.headline)
                    .lineLimit(2)
                Spacer()
                Text(song.gameName)
                    .font(.caption.monospaced().weight(.medium))
                    .foregroundStyle(RhyviaColor.terracotta)
            }
            Text(metadataLine)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if !song.charts.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(song.charts) { chart in
                            DifficultyBadge(
                                difficulty: chart.difficulty,
                                levelDisplay: chart.levelDisplay,
                                chartType: chart.chartType
                            )
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(song.title) by \(song.artist), \(song.gameName), \(song.charts.count) charts.")
    }

    private var metadataLine: String {
        var parts: [String] = []
        if !song.artist.isEmpty { parts.append(song.artist) }
        if !song.genre.isEmpty { parts.append(song.genre) }
        if let bpm = song.bpmText, !bpm.isEmpty { parts.append("BPM \(bpm)") }
        return parts.joined(separator: " · ")
    }
}
