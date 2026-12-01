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
        .navigationTitle("Games Directory")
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
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(game.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    Text(game.shortName)
                        .font(.caption.monospaced().weight(.semibold))
                        .foregroundStyle(RhyviaColor.terracotta)
                }
                Text("Publisher: \(game.publisher)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Scale \(preset.levelScale) · Charts: \(preset.chartTypes.joined(separator: ", "))")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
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
        VStack(spacing: 12) {
            StatusPill(label: title, tone: .warning)
            Text(detail)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(actionTitle, action: action)
                .buttonStyle(.bordered)
        }
        .padding(24)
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
