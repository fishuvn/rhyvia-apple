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
    @State private var showingFilters = false
    @State private var showPadSidebar = false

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
        .sheet(isPresented: $showingFilters) {
            VenueFilterStripView(store: store, games: games)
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
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                headerTitleBlock.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                topHeaderActions.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                headerTitleBlock
                topHeaderActions
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background(ArcadeBackdrop(scene: .map))
    }

    private var headerTitleBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Arcade Map")
                .font(.system(.title2, design: .rounded, weight: .black).italic())
            Text(summaryLine)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(ArcadeScene.map.highlight)
        }
        .accessibilityElement(children: .combine)
    }

    private var summaryLine: String {
        let cabs = store.clusterOutput.totalCabinets
        let venues = store.clusterOutput.totalVenues
        let unknown = store.clusterOutput.unknownInventoryVenueCount
        if store.isUnconfigured { return "Venue search unavailable" }
        if store.isLoading && !store.hasLoadedOnce { return "Finding arcades…" }
        if store.error != nil && store.qualifyingVenues.isEmpty { return "Couldn’t load arcades" }
        if unknown > 0 {
            return "\(cabs) cabs · \(venues) venues · \(unknown) unknown"
        }
        return "\(cabs) cabs · \(venues) venues"
    }

    private var topHeaderActions: some View {
        HStack(spacing: 0) {
            Button { showingFilters = true } label: {
                Image(systemName: store.hasActiveFilters ? "slider.horizontal.3.circle.fill" : "slider.horizontal.3")
                    .foregroundStyle(store.hasActiveFilters ? ArcadeScene.map.highlight : Color.white)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(store.hasActiveFilters ? "Edit active filters" : "Filter arcades")
            Button { store.refresh() } label: {
                Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
            }
            .disabled(store.isLoading || store.isUnconfigured)
            .accessibilityLabel("Refresh venues")
            Button { store.locateMeOnce() } label: {
                Group {
                    if store.isLocating { ProgressView().tint(.white) } else { Image(systemName: "location.fill") }
                }
                .frame(width: 44, height: 44)
            }
            .disabled(store.isLocating)
            .accessibilityLabel("Locate Me")
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    if isRegularLayout {
                        showPadSidebar.toggle()
                    } else {
                        store.viewMode = store.viewMode == .map ? .list : .map
                    }
                }
            } label: {
                Image(systemName: listActionIcon)
                    .frame(width: 44, height: 44)
                    .foregroundStyle(ArcadeScene.map.ink)
                    .background(ArcadeScene.map.highlight, in: Circle())
            }
            .accessibilityLabel(listActionLabel)
        }
        .buttonStyle(.plain)
        .font(.body.bold())
        .background(.black.opacity(0.38), in: Capsule())
    }

    private var listActionIcon: String {
        if isRegularLayout { return "sidebar.left" }
        return store.viewMode == .map ? "list.bullet" : "map"
    }

    private var listActionLabel: String {
        if isRegularLayout { return showPadSidebar ? "Hide list" : "Show list" }
        return store.viewMode == .map ? "Show venue list" : "Show map"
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
                        .padding(.bottom, 36)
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
                ProgressView("Updating arcades…")
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            } else if includeBottomPreview && store.hasLoadedOnce && store.qualifyingVenues.isEmpty
                        && !store.areaDirty && !store.isUnconfigured && store.error == nil {
                VStack(spacing: 6) {
                    Text(store.hasActiveFilters ? "No matching arcades" : "No arcades in this area")
                        .font(.headline)
                    if store.hasActiveFilters {
                        Button("Clear filters") { store.clearAllFilters() }.frame(minHeight: 44)
                    } else {
                        Text("Move the map to explore another area.").font(.subheadline)
                    }
                }
                .multilineTextAlignment(.center)
                .padding(14)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                .padding(.horizontal, 12)
            }
            Spacer()
        }
        .padding(.top, 12)
    }

    private var returnToLocationButton: some View {
        Button {
            store.returnToUserLocation()
        } label: {
            Image(systemName: "location.fill")
                .font(.body.bold())
                .frame(width: 48, height: 48)
        }
        .buttonStyle(.plain)
        .background(.regularMaterial, in: Circle())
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
