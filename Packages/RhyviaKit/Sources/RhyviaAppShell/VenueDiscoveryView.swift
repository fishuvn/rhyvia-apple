import SwiftUI
import RhyviaAuth
import RhyviaCore
import RhyviaDesignSystem

public struct VenueDiscoveryView<MapCanvas: View>: View {
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Bindable private var store: VenueDiscoveryStore
    private let games: [Game]
    private let contributionsStore: VenueContributionsStore?
    private let mediaUploadStore: MediaUploadStore?
    private let currentSession: () -> StoredAuthSession?
    private let mapCanvas: (VenueMapCanvasProps) -> MapCanvas
    @State private var showPadSidebar = true

    public init(
        store: VenueDiscoveryStore,
        games: [Game],
        contributionsStore: VenueContributionsStore? = nil,
        mediaUploadStore: MediaUploadStore? = nil,
        currentSession: @escaping () -> StoredAuthSession? = { nil },
        @ViewBuilder mapCanvas: @escaping (VenueMapCanvasProps) -> MapCanvas
    ) {
        self.store = store
        self.games = games
        self.contributionsStore = contributionsStore
        self.mediaUploadStore = mediaUploadStore
        self.currentSession = currentSession
        self.mapCanvas = mapCanvas
    }

    private var isRegularLayout: Bool {
        #if os(iOS)
        return sizeClass == .regular
        #else
        return true
        #endif
    }

    private var activeGameNames: [String] {
        let lookup = Dictionary(uniqueKeysWithValues: games.map { ($0.slug.lowercased(), $0.shortName) })
        return store.selectedGameSlugs.map { lookup[$0.lowercased()] ?? $0 }
    }

    public var body: some View {
        VStack(spacing: 0) {
            topHeaderBar
            VenueFilterStripView(store: store, games: games)
            VenueStatusBannersView(store: store)
            if isRegularLayout {
                iPadSplitBody
            } else {
                iPhoneCompactBody
            }
        }
        .modifier(HiddenNavigationBarOnIOSModifier())
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                store.handleSceneDidBecomeBackground()
            }
        }
        .sheet(item: $store.detailPresentation) { presentation in
            VenueDetailSheetView(
                presentation: presentation,
                store: store,
                contributionsStore: contributionsStore,
                mediaUploadStore: mediaUploadStore,
                session: currentSession()
            )
        }
    }

    private var topHeaderBar: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    headerTitleBlock
                    topHeaderActions
                }
            } else {
                HStack(spacing: 8) {
                    headerTitleBlock
                    Spacer()
                    topHeaderActions
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var headerTitleBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Arcade Map")
                .font(.title3.bold())
            Text(summaryLine)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var summaryLine: String {
        let cabs = store.clusterOutput.totalCabinets
        let venues = store.clusterOutput.totalVenues
        let unknown = store.clusterOutput.unknownInventoryVenueCount
        if unknown > 0 {
            return "\(cabs) cabs · \(venues) venues · \(unknown) unknown"
        }
        return "\(cabs) cabs · \(venues) venues"
    }

    private var topHeaderActions: some View {
        HStack(spacing: 4) {
            Button {
                store.locateMeOnce()
            } label: {
                if store.isLocating {
                    ProgressView()
                        .frame(minWidth: 44, minHeight: 44)
                } else {
                    Image(systemName: "location")
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .disabled(store.isLocating)
            .accessibilityLabel("Locate Me")

            Button {
                store.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .disabled(store.isLoading || store.isUnconfigured)
            .accessibilityLabel("Refresh venues")

            if isRegularLayout {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        showPadSidebar.toggle()
                    }
                } label: {
                    Label(showPadSidebar ? "Hide List" : "Show List", systemImage: "sidebar.left")
                        .font(.caption.weight(.semibold))
                        .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
            } else {
                let isMap = store.viewMode == .map
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        store.viewMode = isMap ? .list : .map
                    }
                } label: {
                    Label(isMap ? "List" : "Map", systemImage: isMap ? "list.bullet" : "map")
                        .font(.caption.weight(.semibold))
                        .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var iPhoneCompactBody: some View {
        Group {
            if store.viewMode == .list {
                VenueListPanelView(store: store, activeGameNames: activeGameNames)
            } else {
                mapRegionView(includeBottomPreview: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var iPadSplitBody: some View {
        HStack(spacing: 0) {
            if showPadSidebar {
                VStack(spacing: 0) {
                    if let venue = store.selectedVenue {
                        VenuePreviewCard(venue: venue, store: store, activeGameNames: activeGameNames)
                            .padding(10)
                    } else if let cluster = store.selectedCluster {
                        ClusterPreviewCard(cluster: cluster, store: store, activeGameNames: activeGameNames)
                            .padding(10)
                    }
                    VenueListPanelView(store: store, activeGameNames: activeGameNames)
                }
                .frame(width: 340)
                Divider()
            }
            mapRegionView(includeBottomPreview: !showPadSidebar)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func mapRegionView(includeBottomPreview: Bool) -> some View {
        let props = VenueMapCanvasProps(
            markers: store.clusterOutput.markers,
            selectedMarkerID: store.selectedMarkerID,
            mapStyles: store.mapStyles,
            userLocation: store.userLocation,
            cameraCommand: store.cameraCommand,
            onSelectMarker: { marker in store.selectMarker(marker) },
            onViewportChanged: { snapshot in store.onViewportChanged(snapshot) }
        )

        return ZStack {
            mapCanvas(props)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VenueMapOverlayControls(
                store: store,
                activeGameNames: activeGameNames,
                includeBottomPreview: includeBottomPreview
            )
        }
    }
}

private struct VenueMapOverlayControls: View {
    let store: VenueDiscoveryStore
    let activeGameNames: [String]
    let includeBottomPreview: Bool

    var body: some View {
        ZStack {
            bottomOverlay
            topOverlay
        }
    }

    @ViewBuilder
    private var bottomOverlay: some View {
        VStack {
            Spacer()
            if includeBottomPreview, let venue = store.selectedVenue {
                VenuePreviewCard(venue: venue, store: store, activeGameNames: activeGameNames)
                    .padding(12)
            } else if includeBottomPreview, let cluster = store.selectedCluster {
                ClusterPreviewCard(cluster: cluster, store: store, activeGameNames: activeGameNames)
                    .padding(12)
            } else if store.userLocation != nil {
                HStack {
                    Spacer()
                    returnToLocationButton
                        .padding(12)
                }
            }
        }
    }

    private var topOverlay: some View {
        VStack(spacing: 6) {
            if store.areaDirty && !store.isUnconfigured {
                Button {
                    store.searchThisArea()
                } label: {
                    Label("Search this area", systemImage: "magnifyingglass")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(RhyviaColor.terracotta)
            }
            if store.isLoading {
                StatusPill(label: "Updating venues...", tone: .healthy)
            }
            Spacer()
        }
        .padding(.top, 12)
    }

    private var returnToLocationButton: some View {
        Button {
            store.returnToUserLocation()
        } label: {
            Label("My location", systemImage: "location.fill")
                .font(.caption.weight(.semibold))
                .frame(minHeight: 44)
        }
        .buttonStyle(.bordered)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityLabel("Return map to my location")
    }
}

private struct HiddenNavigationBarOnIOSModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        content.toolbar(.hidden, for: .navigationBar)
        #else
        content
        #endif
    }
}

/// Pure SwiftUI fallback canvas used when rendering `VenueDiscoveryView` outside iOS MapLibre
/// (e.g., macOS package tests or previews).
public struct VenueMapFallbackCanvas: View {
    private let props: VenueMapCanvasProps

    public init(props: VenueMapCanvasProps) {
        self.props = props
    }

    public var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "map")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("Map Canvas (\(props.markers.count) markers)")
                .font(.footnote.monospaced())
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.secondary.opacity(0.06))
    }
}
