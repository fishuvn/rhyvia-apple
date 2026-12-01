import Foundation
import Observation
import RhyviaCore

public enum DiscoveryViewMode: String, Equatable, Sendable {
    case map
    case list
}

public enum DiscoverySearchMode: String, Equatable, Sendable {
    case bounds
    case nearby
}

public struct MapViewportSnapshot: Equatable, Sendable {
    public let bounds: ViewportBounds
    public let zoom: Double
    public let userInitiated: Bool

    public init(bounds: ViewportBounds, zoom: Double, userInitiated: Bool) {
        self.bounds = bounds
        self.zoom = zoom
        self.userInitiated = userInitiated
    }
}

public struct MapCameraCommand: Equatable, Sendable {
    public let lat: Double
    public let lng: Double
    public let zoom: Double
    public let bounds: ClusterBounds?
    public let nonce: Int

    public init(lat: Double, lng: Double, zoom: Double, bounds: ClusterBounds? = nil, nonce: Int) {
        self.lat = lat
        self.lng = lng
        self.zoom = zoom
        self.bounds = bounds
        self.nonce = nonce
    }
}

public struct VenueDetailPresentation: Identifiable, Equatable, Sendable {
    public let id: String
    public let slug: String
    public let phase: VenueDetailPhase

    public init(slug: String, phase: VenueDetailPhase) {
        self.id = slug
        self.slug = slug
        self.phase = phase
    }
}

public enum VenueDetailPhase: Equatable, Sendable {
    case loading
    case loaded(detail: PublicVenueDetailResponse, isStale: Bool, notice: String?)
    case error(AppError)
}

public struct VenueMapCanvasProps: Sendable {
    public let markers: [ClusterMarker]
    public let selectedMarkerID: String?
    public let mapStyles: MobileMetaResponse.MapStylesConfig
    public let userLocation: UserLocationFix?
    public let cameraCommand: MapCameraCommand?
    public let onSelectMarker: @MainActor (ClusterMarker?) -> Void
    public let onViewportChanged: @MainActor (MapViewportSnapshot) -> Void

    public init(
        markers: [ClusterMarker],
        selectedMarkerID: String?,
        mapStyles: MobileMetaResponse.MapStylesConfig,
        userLocation: UserLocationFix?,
        cameraCommand: MapCameraCommand?,
        onSelectMarker: @escaping @MainActor (ClusterMarker?) -> Void,
        onViewportChanged: @escaping @MainActor (MapViewportSnapshot) -> Void
    ) {
        self.markers = markers
        self.selectedMarkerID = selectedMarkerID
        self.mapStyles = mapStyles
        self.userLocation = userLocation
        self.cameraCommand = cameraCommand
        self.onSelectMarker = onSelectMarker
        self.onViewportChanged = onViewportChanged
    }
}

@MainActor
@Observable
public final class VenueDiscoveryStore {
    public static let defaultZoom = 11.0
    public static let defaultWorldBounds = ViewportBounds(minLat: -60.0, minLng: -175.0, maxLat: 70.0, maxLng: 175.0)
    static let locateZoom = 13.0
    static let venueFocusZoom = 15.0

    public internal(set) var mapStyles = DefaultVenueRepository.defaultMapStyles
    public var viewMode: DiscoveryViewMode = .map
    public internal(set) var searchMode: DiscoverySearchMode = .bounds

    public internal(set) var selectedGameSlugs: [String] = []
    public internal(set) var verifiedOnly = false
    public internal(set) var workingOnly = false
    public internal(set) var minCabinets = 0
    public internal(set) var statusFilter: VenueStatusFilter = .openAndTempClosed
    public internal(set) var keywordQuery = ""
    public internal(set) var radiusKm = 15.0

    public internal(set) var userLocation: UserLocationFix?
    public internal(set) var isLocating = false
    public internal(set) var locationNotice: String?

    public internal(set) var liveViewport: MapViewportSnapshot?
    public internal(set) var searchedViewport: MapViewportSnapshot?
    public internal(set) var areaDirty = false

    public internal(set) var rawVenues: [VenueSummary] = []
    public internal(set) var qualifyingVenues: [VenueSummary] = []
    public internal(set) var clusterOutput: ClusterOutput = CabinetClusterEngine.clusterVenues(
        ClusterInput(venues: [], zoom: VenueDiscoveryStore.defaultZoom)
    )
    public internal(set) var totalInBounds: Int?
    public internal(set) var truncated = false

    public internal(set) var isLoading = false
    public internal(set) var hasLoadedOnce = false
    public internal(set) var isUnconfigured = false
    public internal(set) var isOfflineFallback = false
    public internal(set) var isStaleData = false
    public internal(set) var statusNotice: String?
    public internal(set) var error: AppError?

    public internal(set) var selectedVenueID: String?
    public internal(set) var selectedClusterID: String?
    public var detailPresentation: VenueDetailPresentation?
    public internal(set) var cameraCommand: MapCameraCommand?

    let repository: any VenueRepositoryProtocol
    let locationProvider: any OneShotLocationProviding
    let viewportDebounceNanoseconds: UInt64
    var searchSequence = 0
    var detailSequence = 0
    var cameraNonce = 0
    var didLoadMapStyles = false
    var debounceTask: Task<Void, Never>?
    var activeSearchTask: Task<Void, Never>?
    var activeDetailTask: Task<Void, Never>?
    var activeLocationTask: Task<Void, Never>?

    public init(
        repository: any VenueRepositoryProtocol,
        locationProvider: any OneShotLocationProviding,
        viewportDebounceNanoseconds: UInt64 = 250_000_000
    ) {
        self.repository = repository
        self.locationProvider = locationProvider
        self.viewportDebounceNanoseconds = viewportDebounceNanoseconds
    }

    public var activeFilterOptions: ClusterFilterOptions {
        ClusterFilterOptions(
            gameSlugs: selectedGameSlugs,
            workingOnly: workingOnly,
            verifiedOnly: verifiedOnly,
            minCabinets: minCabinets,
            status: statusFilter.wireValue
        )
    }

    public var hasActiveFilters: Bool {
        !selectedGameSlugs.isEmpty
            || verifiedOnly
            || workingOnly
            || minCabinets > 0
            || statusFilter != .openAndTempClosed
            || !keywordQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var selectedMarkerID: String? {
        if let venueID = selectedVenueID { return "venue:\(venueID)" }
        return selectedClusterID
    }

    public var selectedVenue: VenueSummary? {
        guard let venueID = selectedVenueID else { return nil }
        return qualifyingVenues.first(where: { $0.id == venueID })
            ?? rawVenues.first(where: { $0.id == venueID })
    }

    public var selectedCluster: GroupClusterMarker? {
        guard let clusterID = selectedClusterID else { return nil }
        for marker in clusterOutput.markers {
            if case .cluster(let group) = marker, group.id == clusterID {
                return group
            }
        }
        return nil
    }

    public var selectedClusterMembers: [VenueSummary] {
        guard let cluster = selectedCluster else { return [] }
        let memberSet = Set(cluster.memberVenueIds)
        return qualifyingVenues.filter { memberSet.contains($0.id) }
    }
}
