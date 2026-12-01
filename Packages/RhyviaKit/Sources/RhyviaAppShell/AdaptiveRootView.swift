import SwiftUI
import RhyviaDesignSystem
import RhyviaNetworking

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

/// Adaptive iPhone (`TabView`) and iPad (`NavigationSplitView` + keyboard shortcuts) root shell.
public struct AdaptiveRootView: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selectedDestination: TopLevelDestination = .map
    private let environment: RhyviaEnvironment

    public init(environment: RhyviaEnvironment) {
        self.environment = environment
    }

    public var body: some View {
        Group {
            if sizeClass == .regular {
                iPadSplitShell
            } else {
                iPhoneTabShell
            }
        }
        .tint(RhyviaColor.terracotta)
    }

    private var iPhoneTabShell: some View {
        TabView(selection: $selectedDestination) {
            ForEach(TopLevelDestination.allCases) { destination in
                NavigationStack {
                    DestinationFoundationView(destination: destination, environment: environment)
                }
                .tabItem {
                    Label(destination.title, systemImage: destination.symbolName)
                }
                .tag(destination)
            }
        }
    }

    private var iPadSplitShell: some View {
        NavigationSplitView {
            List(TopLevelDestination.allCases, selection: $selectedDestination) { destination in
                NavigationLink(value: destination) {
                    Label(destination.title, systemImage: destination.symbolName)
                }
            }
            .navigationTitle("RHYVIA")
        } detail: {
            DestinationFoundationView(destination: selectedDestination, environment: environment)
        }
        .navigationSplitViewStyle(.balanced)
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
