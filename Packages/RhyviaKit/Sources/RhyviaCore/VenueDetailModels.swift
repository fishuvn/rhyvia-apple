import Foundation

public struct VenuesBoundsMeta: Codable, Equatable, Sendable {
    public let count: Int
    public let totalInBounds: Int?
    public let truncated: Bool
    public let limit: Int

    public init(count: Int, totalInBounds: Int? = nil, truncated: Bool = false, limit: Int = 500) {
        self.count = count
        self.totalInBounds = totalInBounds
        self.truncated = truncated
        self.limit = limit
    }
}

public struct VenuesBoundsResponse: Codable, Equatable, Sendable {
    public let venues: [VenueSummary]
    public let configured: Bool
    public let meta: VenuesBoundsMeta

    public init(venues: [VenueSummary] = [], configured: Bool = true, meta: VenuesBoundsMeta) {
        self.venues = venues
        self.configured = configured
        self.meta = meta
    }
}

public struct VenuesNearbyMeta: Codable, Equatable, Sendable {
    public let lat: Double
    public let lng: Double
    public let radiusKm: Double
    public let count: Int
    public let limit: Int
    public let offset: Int

    public init(lat: Double, lng: Double, radiusKm: Double, count: Int, limit: Int = 50, offset: Int = 0) {
        self.lat = lat
        self.lng = lng
        self.radiusKm = radiusKm
        self.count = count
        self.limit = limit
        self.offset = offset
    }
}

public struct VenuesNearbyResponse: Codable, Equatable, Sendable {
    public let venues: [VenueSummary]
    public let configured: Bool
    public let meta: VenuesNearbyMeta

    public init(venues: [VenueSummary] = [], configured: Bool = true, meta: VenuesNearbyMeta) {
        self.venues = venues
        self.configured = configured
        self.meta = meta
    }
}

public struct PublicVenueDetail: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let slug: String
    public let name: String
    public let address: String
    public let city: String
    public let region: String?
    public let countryCode: String
    public let lat: Double
    public let lng: Double
    public let hoursText: String?
    public let websiteURL: String?
    public let notes: String?
    public let status: VenueStatus
    public let isVerified: Bool
    public let verifiedAt: String?
    public let lastInventoryConfirmedAt: String?
    public let totalCabinetCount: Int
    public let workingCabinetCount: Int
    public let inventoryStatus: InventoryStatus
    public let openReportsCount: Int
    public let openHighSeverityReportsCount: Int
    public let updatedAt: String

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
        case hoursText = "hours_text"
        case websiteURL = "website_url"
        case notes
        case status
        case isVerified = "is_verified"
        case verifiedAt = "verified_at"
        case lastInventoryConfirmedAt = "last_inventory_confirmed_at"
        case totalCabinetCount = "total_cabinet_count"
        case workingCabinetCount = "working_cabinet_count"
        case inventoryStatus = "inventory_status"
        case openReportsCount = "open_reports_count"
        case openHighSeverityReportsCount = "open_high_severity_reports_count"
        case updatedAt = "updated_at"
    }

    public init(
        id: String,
        slug: String,
        name: String,
        address: String,
        city: String,
        region: String? = nil,
        countryCode: String,
        lat: Double,
        lng: Double,
        hoursText: String? = nil,
        websiteURL: String? = nil,
        notes: String? = nil,
        status: VenueStatus = .active,
        isVerified: Bool = false,
        verifiedAt: String? = nil,
        lastInventoryConfirmedAt: String? = nil,
        totalCabinetCount: Int = 0,
        workingCabinetCount: Int = 0,
        inventoryStatus: InventoryStatus = .unknown,
        openReportsCount: Int = 0,
        openHighSeverityReportsCount: Int = 0,
        updatedAt: String = ""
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
        self.hoursText = hoursText
        self.websiteURL = websiteURL
        self.notes = notes
        self.status = status
        self.isVerified = isVerified
        self.verifiedAt = verifiedAt
        self.lastInventoryConfirmedAt = lastInventoryConfirmedAt
        self.totalCabinetCount = totalCabinetCount
        self.workingCabinetCount = workingCabinetCount
        self.inventoryStatus = inventoryStatus
        self.openReportsCount = openReportsCount
        self.openHighSeverityReportsCount = openHighSeverityReportsCount
        self.updatedAt = updatedAt
    }
}

public struct PublicVenueCabinetGame: Codable, Equatable, Sendable {
    public let slug: String
    public let name: String
    public let shortName: String
    public let publisher: String?
    public let accentColor: String?

    enum CodingKeys: String, CodingKey {
        case slug
        case name
        case shortName = "short_name"
        case publisher
        case accentColor = "accent_color"
    }

    public init(
        slug: String,
        name: String,
        shortName: String,
        publisher: String? = nil,
        accentColor: String? = nil
    ) {
        self.slug = slug
        self.name = name
        self.shortName = shortName
        self.publisher = publisher
        self.accentColor = accentColor
    }
}

public struct PublicVenueCabinet: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let label: String
    public let versionEdition: String?
    public let paymentType: PaymentType
    public let priceAmount: Double?
    public let priceCurrency: String?
    public let condition: CabinetCondition
    public let conditionNote: String?
    public let lastConfirmedAt: String?
    public let openReportsCount: Int
    public let hasHighSeverityReport: Bool
    public let isWorking: Bool
    public let game: PublicVenueCabinetGame?

    enum CodingKeys: String, CodingKey {
        case id
        case label
        case versionEdition = "version_edition"
        case paymentType = "payment_type"
        case priceAmount = "price_amount"
        case priceCurrency = "price_currency"
        case condition
        case conditionNote = "condition_note"
        case lastConfirmedAt = "last_confirmed_at"
        case openReportsCount = "open_reports_count"
        case hasHighSeverityReport = "has_high_severity_report"
        case isWorking = "is_working"
        case game
    }

    public init(
        id: String,
        label: String,
        versionEdition: String? = nil,
        paymentType: PaymentType = .unknown,
        priceAmount: Double? = nil,
        priceCurrency: String? = nil,
        condition: CabinetCondition = .unknown,
        conditionNote: String? = nil,
        lastConfirmedAt: String? = nil,
        openReportsCount: Int = 0,
        hasHighSeverityReport: Bool = false,
        isWorking: Bool = true,
        game: PublicVenueCabinetGame? = nil
    ) {
        self.id = id
        self.label = label
        self.versionEdition = versionEdition
        self.paymentType = paymentType
        self.priceAmount = priceAmount
        self.priceCurrency = priceCurrency
        self.condition = condition
        self.conditionNote = conditionNote
        self.lastConfirmedAt = lastConfirmedAt
        self.openReportsCount = openReportsCount
        self.hasHighSeverityReport = hasHighSeverityReport
        self.isWorking = isWorking
        self.game = game
    }
}

public struct PublicVenuePhoto: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let cabinetID: String?
    public let mediaURL: String
    public let caption: String?
    public let photoType: String
    public let isCover: Bool
    public let createdAt: String
    public let mediaID: String?
    public let variants: MediaVariantMap?

    enum CodingKeys: String, CodingKey {
        case id
        case cabinetID = "cabinet_id"
        case mediaURL = "media_url"
        case caption
        case photoType = "photo_type"
        case isCover = "is_cover"
        case createdAt = "created_at"
        case mediaID = "media_id"
        case variants
    }

    public init(
        id: String,
        cabinetID: String? = nil,
        mediaURL: String,
        caption: String? = nil,
        photoType: String = "atmosphere",
        isCover: Bool = false,
        createdAt: String = "",
        mediaID: String? = nil,
        variants: MediaVariantMap? = nil
    ) {
        self.id = id
        self.cabinetID = cabinetID
        self.mediaURL = mediaURL
        self.caption = caption
        self.photoType = photoType
        self.isCover = isCover
        self.createdAt = createdAt
        self.mediaID = mediaID
        self.variants = variants
    }

    public func displayURL(preferred: MediaImageVariant) -> String? {
        if let variants {
            return variants.pickDisplayURL(preferred: preferred, fallbackURL: mediaURL)
        }
        let trimmed = mediaURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

public struct PublicVenueDetailResponse: Codable, Equatable, Sendable {
    public let venue: PublicVenueDetail
    public let games: [VenueGameAggregate]
    public let cabinets: [PublicVenueCabinet]
    public let photos: [PublicVenuePhoto]

    public init(
        venue: PublicVenueDetail,
        games: [VenueGameAggregate] = [],
        cabinets: [PublicVenueCabinet] = [],
        photos: [PublicVenuePhoto] = []
    ) {
        self.venue = venue
        self.games = games
        self.cabinets = cabinets
        self.photos = photos
    }
}

public struct VenueBoundsQuery: Equatable, Sendable {
    public let bounds: ViewportBounds
    public let gameSlugs: [String]
    public let verifiedOnly: Bool
    public let workingOnly: Bool
    public let minCabinets: Int
    public let statusFilter: VenueStatusFilter
    public let keyword: String
    public let limit: Int

    public init(
        bounds: ViewportBounds,
        gameSlugs: [String] = [],
        verifiedOnly: Bool = false,
        workingOnly: Bool = false,
        minCabinets: Int = 0,
        statusFilter: VenueStatusFilter = .openAndTempClosed,
        keyword: String = "",
        limit: Int = 500
    ) {
        self.bounds = bounds
        self.gameSlugs = gameSlugs
        self.verifiedOnly = verifiedOnly
        self.workingOnly = workingOnly
        self.minCabinets = minCabinets
        self.statusFilter = statusFilter
        self.keyword = keyword
        self.limit = limit
    }
}

public struct VenueNearbyQuery: Equatable, Sendable {
    public let lat: Double
    public let lng: Double
    public let radiusKm: Double
    public let gameSlugs: [String]
    public let verifiedOnly: Bool
    public let workingOnly: Bool
    public let minCabinets: Int
    public let statusFilter: VenueStatusFilter
    public let keyword: String
    public let limit: Int
    public let offset: Int

    public init(
        lat: Double,
        lng: Double,
        radiusKm: Double = 15.0,
        gameSlugs: [String] = [],
        verifiedOnly: Bool = false,
        workingOnly: Bool = false,
        minCabinets: Int = 0,
        statusFilter: VenueStatusFilter = .openAndTempClosed,
        keyword: String = "",
        limit: Int = 50,
        offset: Int = 0
    ) {
        self.lat = lat
        self.lng = lng
        self.radiusKm = radiusKm
        self.gameSlugs = gameSlugs
        self.verifiedOnly = verifiedOnly
        self.workingOnly = workingOnly
        self.minCabinets = minCabinets
        self.statusFilter = statusFilter
        self.keyword = keyword
        self.limit = limit
        self.offset = offset
    }
}
