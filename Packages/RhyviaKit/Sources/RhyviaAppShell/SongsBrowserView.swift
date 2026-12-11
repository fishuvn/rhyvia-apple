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
            contentBody
        }
        .navigationTitle("Songs")
        .searchable(text: $searchDraft, prompt: "Search songs, artists, or genres")
        .navigationDestination(isPresented: $showGamesDirectory) {
            GamesDirectoryView(store: store) { game in
                showGamesDirectory = false
                Task {
                    await store.openGameSongs(slug: game.slug)
                    searchDraft = store.songQuery.query ?? ""
                }
            }
        }
        .onChange(of: searchDraft) { oldText, newText in
            if newText.isEmpty && !oldText.isEmpty && store.songQuery.query?.isEmpty == false {
                var next = store.songQuery
                next.query = nil
                next.page = 1
                Task { await store.searchSongs(next) }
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
        VStack(spacing: 4) {
            if !hasFilters {
                Button { showGamesDirectory = true } label: {
                    ArcadeBanner(scene: .songs, title: "Browse Games", detail: "Chart types and difficulty levels")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Browse Games")
            }
            HStack {
                if hasFilters {
                    Button {
                        Task { await resetSearch() }
                    } label: {
                        Label("Clear filters", systemImage: "xmark.circle.fill")
                    }
                } else {
                    Text("Song catalog").font(.headline)
                }
                Spacer()
                Menu {
                    ForEach(SongSortOption.allCases) { option in
                        Button { selectSort(option) } label: {
                            if store.songQuery.sort == option {
                                Label(option.displayLabel, systemImage: "checkmark")
                            } else {
                                Text(option.displayLabel)
                            }
                        }
                    }
                } label: {
                    Label(store.songQuery.sort.displayLabel, systemImage: "arrow.up.arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                }
            }
            if hasFilters {
                HStack {
                    Button("Browse Games") { showGamesDirectory = true }
                    Spacer()
                    Text(filterDescription).foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private var filterDescription: String {
        let query = store.songQuery
        let game = store.allGames.first { $0.slug == query.gameSlug }?.name ?? query.gameSlug
        let fields = [game, query.difficulty, query.version, query.genre]
        return fields.compactMap { $0 }.joined(separator: " · ")
    }

    private var hasFilters: Bool {
        let query = store.songQuery
        return query.gameSlug != nil || query.difficulty != nil || query.genre != nil
            || query.version != nil || query.minLevel != nil || query.maxLevel != nil
    }

    private func resetSearch() async {
        await store.clearSongFilters()
        searchDraft = ""
    }

    private func selectSort(_ option: SongSortOption) {
        var next = store.songQuery
        next.sort = option
        next.page = 1
        Task { await store.searchSongs(next) }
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
            if hasActiveFilters {
                CatalogEmptyView(
                    title: "No matching songs",
                    detail: "Try another title or change the filters.",
                    actionTitle: "Show all songs"
                ) {
                    Task { await resetSearch() }
                }
            } else {
                CatalogEmptyView(
                    title: "No songs yet",
                    detail: "The catalog is empty. Browse Games to explore chart types and level scales.",
                    actionTitle: "Refresh"
                ) {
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
                    .font(.caption.bold())
                    .foregroundStyle(.tint)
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
