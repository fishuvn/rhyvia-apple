import Foundation

public enum VenueStatus: String, Codable, CaseIterable, Equatable, Sendable {
    case active
    case temporarilyClosed = "temporarily_closed"
    case permanentlyClosed = "permanently_closed"
}

public enum InventoryStatus: String, Codable, CaseIterable, Equatable, Sendable {
    case confirmed
    case zeroConfirmed = "zero_confirmed"
    case unknown
}

public enum VenueStatusFilter: String, CaseIterable, Identifiable, Equatable, Sendable {
    case openAndTempClosed
    case activeOnly
    case temporarilyClosedOnly
    case permanentlyClosedOnly
    case all

    public var id: String { rawValue }

    public var wireValue: String? {
        switch self {
        case .openAndTempClosed: nil
        case .activeOnly: "active"
        case .temporarilyClosedOnly: "temporarily_closed"
        case .permanentlyClosedOnly: "permanently_closed"
        case .all: "all"
        }
    }

    public var label: String {
        switch self {
        case .openAndTempClosed: "Open & temp closed"
        case .activeOnly: "Open only"
        case .temporarilyClosedOnly: "Temp closed"
        case .permanentlyClosedOnly: "Closed"
        case .all: "All statuses"
        }
    }
}

public enum CabinetCondition: String, Codable, CaseIterable, Equatable, Sendable {
    case working
    case minorIssue = "minor_issue"
    case outOfOrder = "out_of_order"
    case unknown

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self = CabinetCondition(rawValue: raw) ?? .unknown
    }
}

public enum PaymentType: String, Codable, CaseIterable, Equatable, Sendable {
    case coins
    case card
    case cashless
    case both
    case unknown

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self = PaymentType(rawValue: raw) ?? .unknown
    }
}

public struct VenueGameAggregate: Codable, Equatable, Identifiable, Sendable {
    public var id: String { slug }
    public let slug: String
    public let name: String
    public let shortName: String
    public let accentColor: String?
    public let cabinetCount: Int
    public let workingCount: Int

    enum CodingKeys: String, CodingKey {
        case slug
        case name
        case shortName = "short_name"
        case accentColor = "accent_color"
        case cabinetCount = "cabinet_count"
        case workingCount = "working_count"
    }

    public init(
        slug: String,
        name: String,
        shortName: String,
        accentColor: String? = nil,
        cabinetCount: Int,
        workingCount: Int
    ) {
        self.slug = slug
        self.name = name
        self.shortName = shortName
        self.accentColor = accentColor
        self.cabinetCount = cabinetCount
        self.workingCount = workingCount
    }
}

public struct VenueSummary: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let slug: String
    public let name: String
    public let address: String
    public let city: String
    public let region: String?
    public let countryCode: String
    public let lat: Double
    public let lng: Double
    public let status: VenueStatus
    public let isVerified: Bool
    public let verifiedAt: String?
    public let lastInventoryConfirmedAt: String?
    public let totalCabinetCount: Int?
    public let inventoryStatus: InventoryStatus?
    public let games: [VenueGameAggregate]
    public let openReportsCount: Int
    public let distanceKm: Double?

    enum CodingKeys: String, CodingKey {
        case id
        case slug
        case name
        case address
        case city
        case region
        case countryCode = "country_code"
        case lat
        case lng
        case status
        case isVerified = "is_verified"
        case verifiedAt = "verified_at"
        case lastInventoryConfirmedAt = "last_inventory_confirmed_at"
        case totalCabinetCount = "total_cabinet_count"
        case inventoryStatus = "inventory_status"
        case games
        case openReportsCount = "open_reports_count"
        case distanceKm = "distance_km"
    }

    public init(
        id: String,
        slug: String,
        name: String,
        address: String = "",
        city: String = "",
        region: String? = nil,
        countryCode: String = "",
        lat: Double,
        lng: Double,
        status: VenueStatus = .active,
        isVerified: Bool = false,
        verifiedAt: String? = nil,
        lastInventoryConfirmedAt: String? = nil,
        totalCabinetCount: Int? = nil,
        inventoryStatus: InventoryStatus? = nil,
        games: [VenueGameAggregate] = [],
        openReportsCount: Int = 0,
        distanceKm: Double? = nil
    ) {
        self.id = id
        self.slug = slug
        self.name = name
        self.address = address
        self.city = city
        self.region = region
        self.countryCode = countryCode
        self.lat = lat
        self.lng = lng
        self.status = status
        self.isVerified = isVerified
        self.verifiedAt = verifiedAt
        self.lastInventoryConfirmedAt = lastInventoryConfirmedAt
        self.totalCabinetCount = totalCabinetCount
        self.inventoryStatus = inventoryStatus
        self.games = games
        self.openReportsCount = openReportsCount
        self.distanceKm = distanceKm
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        slug = try container.decode(String.self, forKey: .slug)
        name = try container.decode(String.self, forKey: .name)
        address = try container.decodeIfPresent(String.self, forKey: .address) ?? ""
        city = try container.decodeIfPresent(String.self, forKey: .city) ?? ""
        region = try container.decodeIfPresent(String.self, forKey: .region)
        countryCode = try container.decodeIfPresent(String.self, forKey: .countryCode) ?? ""
        lat = try container.decode(Double.self, forKey: .lat)
        lng = try container.decode(Double.self, forKey: .lng)
        status = try container.decodeIfPresent(VenueStatus.self, forKey: .status) ?? .active
        isVerified = try container.decodeIfPresent(Bool.self, forKey: .isVerified) ?? false
        verifiedAt = try container.decodeIfPresent(String.self, forKey: .verifiedAt)
        lastInventoryConfirmedAt = try container.decodeIfPresent(String.self, forKey: .lastInventoryConfirmedAt)
        totalCabinetCount = try container.decodeIfPresent(Int.self, forKey: .totalCabinetCount)
        inventoryStatus = try container.decodeIfPresent(InventoryStatus.self, forKey: .inventoryStatus)
        games = try container.decodeIfPresent([VenueGameAggregate].self, forKey: .games) ?? []
        openReportsCount = try container.decodeIfPresent(Int.self, forKey: .openReportsCount) ?? 0
        distanceKm = try container.decodeIfPresent(Double.self, forKey: .distanceKm)
    }

    public func withDistanceKm(_ newDistanceKm: Double?) -> VenueSummary {
        VenueSummary(
            id: id,
            slug: slug,
            name: name,
            address: address,
            city: city,
            region: region,
            countryCode: countryCode,
            lat: lat,
            lng: lng,
            status: status,
            isVerified: isVerified,
            verifiedAt: verifiedAt,
            lastInventoryConfirmedAt: lastInventoryConfirmedAt,
            totalCabinetCount: totalCabinetCount,
            inventoryStatus: inventoryStatus,
            games: games,
            openReportsCount: openReportsCount,
            distanceKm: newDistanceKm
        )
    }
}

public struct ViewportBounds: Codable, Equatable, Sendable {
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

    public var isValid: Bool {
        minLat.isFinite && maxLat.isFinite && minLng.isFinite && maxLng.isFinite
            && minLat >= -90 && maxLat <= 90 && minLat <= maxLat
            && minLng >= -1080 && maxLng <= 1080
    }
}

public enum VenueSlugValidator {
    private static let allowedPattern = "^[a-z0-9]+(?:-[a-z0-9]+)*$"

    public static func isValid(_ slug: String) -> Bool {
        guard !slug.isEmpty, slug.count <= 80 else { return false }
        return slug.range(of: allowedPattern, options: .regularExpression) != nil
    }
}
