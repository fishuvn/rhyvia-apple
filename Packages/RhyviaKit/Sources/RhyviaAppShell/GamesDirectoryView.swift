import SwiftUI
import RhyviaCore
import RhyviaDesignSystem

public struct GamesDirectoryView: View {
    private let store: CatalogFeatureStore
    private let onOpenGameSongs: (Game) -> Void

    public init(store: CatalogFeatureStore, onOpenGameSongs: @escaping (Game) -> Void) {
        self.store = store
        self.onOpenGameSongs = onOpenGameSongs
    }

    private var searchBinding: Binding<String> {
        Binding(
            get: { store.gameSearchText },
            set: { store.updateGameSearch($0) }
        )
    }

    public var body: some View {
        Group {
            switch store.gamesState {
            case .loading:
                ProgressView("Loading games directory…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .error(let error):
                CatalogErrorView(message: error.message) {
                    Task { await store.loadGames(forceRefresh: true) }
                }
            case .empty(let query):
                CatalogEmptyView(
                    title: "No matching rhythm games",
                    detail: query.isEmpty
                        ? "The games directory is currently empty."
                        : "No games matched \"\(query)\".",
                    actionTitle: query.isEmpty ? "Retry" : "Clear Search"
                ) {
                    if query.isEmpty {
                        Task { await store.loadGames(forceRefresh: true) }
                    } else {
                        store.updateGameSearch("")
                    }
                }
            case .content(let games, let isOfflineFallback, let isStale, let notice):
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if isOfflineFallback || isStale {
                            StatusPill(
                                label: notice ?? "Offline — showing cached games",
                                tone: .warning
                            )
                        }
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 260), spacing: 12)],
                            spacing: 12
                        ) {
                            ForEach(games) { game in
                                GameDirectoryCard(game: game) {
                                    onOpenGameSongs(game)
                                }
                            }
                        }
                    }
                    .padding(16)
                }
            }
        }
        .navigationTitle("Browse Games")
        .searchable(text: searchBinding, prompt: "Search games or publishers")
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    Task { await store.loadGames(forceRefresh: true) }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .accessibilityLabel("Refresh games directory")
            }
        }
        .task {
            if case .loading = store.gamesState {
                await store.loadGames()
            }
        }
    }
}

private struct GameDirectoryCard: View {
    let game: Game
    let onTap: () -> Void

    private var preset: GamePresetMetadata {
        CanonicalGamesCatalog.preset(for: game.slug)
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                ArcadeArtwork(scene: .songs, catalogIndex: game.sortOrder)
                    .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 5) {
                    Text(game.name)
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(.primary)
                    Text(game.publisher)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Level \(preset.levelScale) · \(preset.chartTypes.joined(separator: ", "))")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            }
            .padding(16)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 22))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(game.name) by \(game.publisher), level scale \(preset.levelScale). Open songs."
        )
    }
}

public struct CatalogEmptyView: View {
    let title: String
    let detail: String
    let actionTitle: String
    let action: () -> Void

    public var body: some View {
        ScrollView {
            ContentUnavailableView {
                Label(title, systemImage: "music.note.list")
            } description: {
                Text(detail)
            } actions: {
                Button(actionTitle, action: action)
                    .buttonStyle(.bordered)
                    .controlSize(.large)
            }
            .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

public struct CatalogErrorView: View {
    let message: String
    let onRetry: () -> Void

    public var body: some View {
        VStack(spacing: 12) {
            StatusPill(label: "Unable to load catalog", tone: .critical)
            Text(message)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Retry", action: onRetry)
                .buttonStyle(.borderedProminent)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
