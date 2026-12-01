import Foundation

public struct ClusterFilterOptions: Codable, Equatable, Sendable {
    public let gameSlugs: [String]
    public let workingOnly: Bool
    public let verifiedOnly: Bool
    public let minCabinets: Int
    public let status: String?

    public init(
        gameSlugs: [String] = [],
        workingOnly: Bool = false,
        verifiedOnly: Bool = false,
        minCabinets: Int = 0,
        status: String? = nil
    ) {
        self.gameSlugs = gameSlugs
        self.workingOnly = workingOnly
        self.verifiedOnly = verifiedOnly
        self.minCabinets = minCabinets
        self.status = status
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        gameSlugs = try container.decodeIfPresent([String].self, forKey: .gameSlugs) ?? []
        workingOnly = try container.decodeIfPresent(Bool.self, forKey: .workingOnly) ?? false
        verifiedOnly = try container.decodeIfPresent(Bool.self, forKey: .verifiedOnly) ?? false
        minCabinets = try container.decodeIfPresent(Int.self, forKey: .minCabinets) ?? 0
        status = try container.decodeIfPresent(String.self, forKey: .status)
    }
}

public struct ClusterInput: Equatable, Sendable {
    public let venues: [VenueSummary]
    public let zoom: Double
    public let filter: ClusterFilterOptions?
    public let radiusPx: Double?
    public let totalInBounds: Int?
    public let truncated: Bool

    public init(
        venues: [VenueSummary],
        zoom: Double,
        filter: ClusterFilterOptions? = nil,
        radiusPx: Double? = nil,
        totalInBounds: Int? = nil,
        truncated: Bool = false
    ) {
        self.venues = venues
        self.zoom = zoom
        self.filter = filter
        self.radiusPx = radiusPx
        self.totalInBounds = totalInBounds
        self.truncated = truncated
    }
}

public struct ClusterBounds: Codable, Equatable, Sendable {
    public let minLat: Double
    public let minLng: Double
    public let maxLat: Double
    public let maxLng: Double

    public init(minLat: Double, minLng: Double, maxLat: Double, maxLng: Double) {
        self.minLat = minLat
        self.minLng = minLng
        self.maxLat = maxLat
        self.maxLng = maxLng
    }
}

public struct VenueClusterMarker: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let venueId: String
    public let slug: String
    public let name: String
    public let lat: Double
    public let lng: Double
    public let cabinetCount: Int?
    public let workingCount: Int
    public let inventoryStatus: InventoryStatus
    public let badgeLabel: String
    public let isVerified: Bool
    public let openReportsCount: Int

    public init(
        id: String,
        venueId: String,
        slug: String,
        name: String,
        lat: Double,
        lng: Double,
        cabinetCount: Int?,
        workingCount: Int,
        inventoryStatus: InventoryStatus,
        badgeLabel: String,
        isVerified: Bool,
        openReportsCount: Int
    ) {
        self.id = id
        self.venueId = venueId
        self.slug = slug
        self.name = name
        self.lat = lat
        self.lng = lng
        self.cabinetCount = cabinetCount
        self.workingCount = workingCount
        self.inventoryStatus = inventoryStatus
        self.badgeLabel = badgeLabel
        self.isVerified = isVerified
        self.openReportsCount = openReportsCount
    }
}

public struct GroupClusterMarker: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let lat: Double
    public let lng: Double
    public let totalCabinets: Int
    public let venueCount: Int
    public let unknownInventoryVenueCount: Int
    public let badgeLabel: String
    public let summaryLabel: String
    public let isColocated: Bool
    public let bounds: ClusterBounds
    public let memberVenueIds: [String]

    public init(
        id: String,
        lat: Double,
        lng: Double,
        totalCabinets: Int,
        venueCount: Int,
        unknownInventoryVenueCount: Int,
        badgeLabel: String,
        summaryLabel: String,
        isColocated: Bool,
        bounds: ClusterBounds,
        memberVenueIds: [String]
    ) {
        self.id = id
        self.lat = lat
        self.lng = lng
        self.totalCabinets = totalCabinets
        self.venueCount = venueCount
        self.unknownInventoryVenueCount = unknownInventoryVenueCount
        self.badgeLabel = badgeLabel
        self.summaryLabel = summaryLabel
        self.isColocated = isColocated
        self.bounds = bounds
        self.memberVenueIds = memberVenueIds
    }
}

public enum ClusterMarker: Equatable, Identifiable, Sendable {
    case venue(VenueClusterMarker)
    case cluster(GroupClusterMarker)

    public var id: String {
        switch self {
        case .venue(let marker): marker.id
        case .cluster(let marker): marker.id
        }
    }

    public var lat: Double {
        switch self {
        case .venue(let marker): marker.lat
        case .cluster(let marker): marker.lat
        }
    }

    public var lng: Double {
        switch self {
        case .venue(let marker): marker.lng
        case .cluster(let marker): marker.lng
        }
    }

    public var badgeLabel: String {
        switch self {
        case .venue(let marker): marker.badgeLabel
        case .cluster(let marker): marker.badgeLabel
        }
    }
}

public struct ClusterOutput: Equatable, Sendable {
    public let engineVersion: Int
    public let zoom: Double
    public let effectiveZoom: Double
    public let totalVenues: Int
    public let totalCabinets: Int
    public let unknownInventoryVenueCount: Int
    public let totalInBounds: Int?
    public let truncated: Bool
    public let isExhaustive: Bool
    public let filteredByGames: [String]
    public let workingOnly: Bool
    public let markers: [ClusterMarker]

    public init(
        engineVersion: Int,
        zoom: Double,
        effectiveZoom: Double,
        totalVenues: Int,
        totalCabinets: Int,
        unknownInventoryVenueCount: Int,
        totalInBounds: Int?,
        truncated: Bool,
        isExhaustive: Bool,
        filteredByGames: [String],
        workingOnly: Bool,
        markers: [ClusterMarker]
    ) {
        self.engineVersion = engineVersion
        self.zoom = zoom
        self.effectiveZoom = effectiveZoom
        self.totalVenues = totalVenues
        self.totalCabinets = totalCabinets
        self.unknownInventoryVenueCount = unknownInventoryVenueCount
        self.totalInBounds = totalInBounds
        self.truncated = truncated
        self.isExhaustive = isExhaustive
        self.filteredByGames = filteredByGames
        self.workingOnly = workingOnly
        self.markers = markers
    }
}

public struct EffectiveCabinetResult: Equatable, Sendable {
    public let included: Bool
    public let effectiveCount: Int?
    public let workingCount: Int
    public let inventoryStatus: InventoryStatus

    public init(
        included: Bool,
        effectiveCount: Int?,
        workingCount: Int,
        inventoryStatus: InventoryStatus
    ) {
        self.included = included
        self.effectiveCount = effectiveCount
        self.workingCount = workingCount
        self.inventoryStatus = inventoryStatus
    }
}

public struct MercatorPoint: Equatable, Sendable {
    public let pixelX: Double
    public let pixelY: Double
    public let worldSize: Double

    public init(pixelX: Double, pixelY: Double, worldSize: Double) {
        self.pixelX = pixelX
        self.pixelY = pixelY
        self.worldSize = worldSize
    }
}
