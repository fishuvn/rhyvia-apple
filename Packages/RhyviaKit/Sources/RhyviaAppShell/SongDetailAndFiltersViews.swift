import SwiftUI
import RhyviaCore
import RhyviaDesignSystem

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

struct ChartDetailSheet: View {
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

struct SongFiltersSheet: View {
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
                                SongFilterUpdate(
                                    gameSlug: selectedGameSlug,
                                    genre: selectedGenre,
                                    difficulty: selectedDifficulty,
                                    minLevel: Double(minLevelText.trimmingCharacters(in: .whitespacesAndNewlines)),
                                    maxLevel: Double(maxLevelText.trimmingCharacters(in: .whitespacesAndNewlines)),
                                    version: selectedVersion,
                                    sort: store.songQuery.sort
                                )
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
