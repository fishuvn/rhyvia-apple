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

    public init(store: CatalogFeatureStore) {
        self.store = store
    }

    public var body: some View {
        VStack(spacing: 0) {
            sortAndFilterBar
            Divider()
            contentBody
        }
        .navigationTitle("Song & Chart DB")
        .searchable(text: $searchDraft, prompt: "Search songs, artists, or genres")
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
                ForEach(SongSortOption.allCases) { option in
                    let selected = store.songQuery.sort == option
                    Button {
                        Task {
                            await store.updateSongFilters(
                                gameSlug: store.songQuery.gameSlug,
                                genre: store.songQuery.genre,
                                difficulty: store.songQuery.difficulty,
                                minLevel: store.songQuery.minLevel,
                                maxLevel: store.songQuery.maxLevel,
                                version: store.songQuery.version,
                                sort: option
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

public struct SongDetailView: View {
    private let song: Song
    private let store: CatalogFeatureStore
    private let onSelectChart: (SongChart) -> Void

    public init(
        song: Song,
        store: CatalogFeatureStore,
        onSelectChart: @escaping (SongChart) -> Void
    ) {
        self.song = song
        self.store = store
        self.onSelectChart = onSelectChart
    }

    private var curatedSongURL: URL? {
        YoutubeQueryBuilder.sanitizeCuratedYoutubeURL(song.youtubeURL).flatMap(URL.init(string:))
    }

    private var searchSongURL: URL? {
        URL(
            string: YoutubeQueryBuilder.buildGameplaySearchURL(
                gameName: song.gameName,
                title: song.title
            )
        )
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(song.title)
                        .font(.title2.bold())
                    Text(song.artist)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Game: \(song.gameName)")
                    if !song.genre.isEmpty { Text("Genre: \(song.genre)") }
                    if let bpm = song.bpmText, !bpm.isEmpty { Text("BPM: \(bpm)") }
                    if let version = song.versionAdded, !version.isEmpty { Text("Version: \(version)") }
                    if let date = song.releaseDate, !date.isEmpty { Text("Release Date: \(date)") }
                    if song.isLocked {
                        StatusPill(label: "Catalog entry locked", tone: .warning)
                    }
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))

                HStack(spacing: 10) {
                    if let curatedSongURL {
                        Link(destination: curatedSongURL) {
                            Label("Curated Video", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    if let searchSongURL {
                        Link(destination: searchSongURL) {
                            Label("YouTube Gameplay", systemImage: "magnifyingglass")
                        }
                        .buttonStyle(.bordered)
                    }
                }

                Divider()

                Text("Charts (\(song.charts.count))")
                    .font(.headline)

                if song.charts.isEmpty {
                    Text("No chart metadata published for this song yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(song.charts) { chart in
                        Button {
                            onSelectChart(chart)
                        } label: {
                            HStack {
                                DifficultyBadge(
                                    difficulty: chart.difficulty,
                                    levelDisplay: chart.levelDisplay,
                                    chartType: chart.chartType
                                )
                                Spacer()
                                Text(chartMetaSummary(chart))
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(12)
                            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(
                            "\(chart.difficulty) \(chart.chartType) level \(chart.levelDisplay). Inspect chart details."
                        )
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle("Song Details")
        .task(id: song.id) {
            await store.openSong(song)
        }
    }

    private func chartMetaSummary(_ chart: SongChart) -> String {
        var parts: [String] = []
        if let notes = chart.totalNotes { parts.append("\(notes) notes") }
        if let designer = chart.noteDesigner, !designer.isEmpty { parts.append(designer) }
        return parts.isEmpty ? "View chart" : parts.joined(separator: " · ")
    }
}

private struct ChartDetailSheet: View {
    let song: Song
    let chart: SongChart
    @Environment(\.dismiss) private var dismiss

    private var curatedURL: URL? {
        YoutubeQueryBuilder.sanitizeCuratedYoutubeURL(chart.youtubeURL).flatMap(URL.init(string:))
    }

    private var gameplayURL: URL? {
        URL(
            string: YoutubeQueryBuilder.buildGameplaySearchURL(
                gameName: song.gameName,
                title: song.title,
                difficulty: chart.difficulty,
                chartType: chart.chartType
            )
        )
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text(song.title)
                    .font(.title3.bold())
                DifficultyBadge(
                    difficulty: chart.difficulty,
                    levelDisplay: chart.levelDisplay,
                    chartType: chart.chartType
                )
                VStack(alignment: .leading, spacing: 6) {
                    Text("Chart Type: \(chart.chartType)")
                    if let levelValue = chart.levelValue {
                        Text("Numeric Level: \(String(format: "%.1f", levelValue))")
                    }
                    if let totalNotes = chart.totalNotes {
                        Text("Total Notes: \(totalNotes)")
                    }
                    if let designer = chart.noteDesigner, !designer.isEmpty {
                        Text("Note Designer: \(designer)")
                    }
                }
                .font(.subheadline)

                HStack(spacing: 10) {
                    if let curatedURL {
                        Link(destination: curatedURL) {
                            Label("Watch Curated", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    if let gameplayURL {
                        Link(destination: gameplayURL) {
                            Label("YouTube Gameplay", systemImage: "magnifyingglass")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .navigationTitle("Chart Detail")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct SongFiltersSheet: View {
    let store: CatalogFeatureStore
    @Environment(\.dismiss) private var dismiss

    @State private var selectedGameSlug: String?
    @State private var selectedGenre: String?
    @State private var selectedDifficulty: String?
    @State private var selectedVersion: String?
    @State private var minLevelText = ""
    @State private var maxLevelText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Game") {
                    Picker("Game", selection: $selectedGameSlug) {
                        Text("All Games").tag(Optional<String>.none)
                        ForEach(store.allGames) { game in
                            Text(game.name).tag(Optional(game.slug))
                        }
                    }
                }

                Section("Difficulty") {
                    let preset = CanonicalGamesCatalog.preset(for: selectedGameSlug)
                    Picker("Difficulty", selection: $selectedDifficulty) {
                        Text("Any").tag(Optional<String>.none)
                        ForEach(preset.difficulties, id: \.self) { diff in
                            Text(diff).tag(Optional(diff))
                        }
                    }
                }

                if !store.facets.genres.isEmpty {
                    Section("Genre") {
                        Picker("Genre", selection: $selectedGenre) {
                            Text("Any").tag(Optional<String>.none)
                            ForEach(store.facets.genres, id: \.self) { genre in
                                Text(genre).tag(Optional(genre))
                            }
                        }
                    }
                }

                if !store.facets.versions.isEmpty {
                    Section("Version") {
                        Picker("Version", selection: $selectedVersion) {
                            Text("Any").tag(Optional<String>.none)
                            ForEach(store.facets.versions, id: \.self) { version in
                                Text(version).tag(Optional(version))
                            }
                        }
                    }
                }

                Section("Level Range (0–50)") {
                    TextField("Min Level", text: $minLevelText)
                    TextField("Max Level", text: $maxLevelText)
                }
            }
            .navigationTitle("Filter Songs")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear") {
                        Task {
                            await store.clearSongFilters()
                            dismiss()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        Task {
                            await store.updateSongFilters(
                                gameSlug: selectedGameSlug,
                                genre: selectedGenre,
                                difficulty: selectedDifficulty,
                                minLevel: Double(minLevelText.trimmingCharacters(in: .whitespacesAndNewlines)),
                                maxLevel: Double(maxLevelText.trimmingCharacters(in: .whitespacesAndNewlines)),
                                version: selectedVersion,
                                sort: store.songQuery.sort
                            )
                            dismiss()
                        }
                    }
                }
            }
            .onAppear {
                selectedGameSlug = store.songQuery.gameSlug
                selectedGenre = store.songQuery.genre
                selectedDifficulty = store.songQuery.difficulty
                selectedVersion = store.songQuery.version
                minLevelText = store.songQuery.minLevel.map(String.init) ?? ""
                maxLevelText = store.songQuery.maxLevel.map(String.init) ?? ""
            }
        }
    }
}
