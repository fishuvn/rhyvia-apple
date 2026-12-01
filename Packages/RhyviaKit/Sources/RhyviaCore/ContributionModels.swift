import Foundation

public enum UUIDValidator {
    public static func isValid(_ value: String?) -> Bool {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              trimmed.count == 36 else {
            return false
        }
        return UUID(uuidString: trimmed) != nil
    }

    public static func newID() -> String {
        UUID().uuidString.lowercased()
    }
}

public enum ProblemReportCategory: String, CaseIterable, Codable, Equatable, Sendable {
    case hardwareIssue = "hardware_issue"
    case networkOffline = "network_offline"
    case paymentIssue = "payment_issue"
    case venueClosed = "venue_closed"
    case wrongLocation = "wrong_location"
    case other

    public var label: String {
        switch self {
        case .hardwareIssue: "Hardware issue"
        case .networkOffline: "Network offline"
        case .paymentIssue: "Payment issue"
        case .venueClosed: "Venue closed"
        case .wrongLocation: "Wrong location"
        case .other: "Other"
        }
    }
}

public enum ProblemReportSeverity: String, CaseIterable, Codable, Equatable, Sendable {
    case low
    case medium
    case high

    public var label: String {
        switch self {
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        }
    }
}

public enum ProblemReportStatus: String, CaseIterable, Codable, Equatable, Sendable {
    case open
    case acknowledged
    case resolved
    case dismissed

    public var label: String {
        switch self {
        case .open: "Open"
        case .acknowledged: "Acknowledged"
        case .resolved: "Resolved"
        case .dismissed: "Dismissed"
        }
    }
}

public struct ProblemReportDraft: Equatable, Sendable {
    public var clientRequestID: String
    public var venueID: String
    public var cabinetID: String?
    public var category: ProblemReportCategory
    public var severity: ProblemReportSeverity
    public var title: String
    public var description: String

    public init(
        clientRequestID: String = UUIDValidator.newID(),
        venueID: String,
        cabinetID: String? = nil,
        category: ProblemReportCategory = .hardwareIssue,
        severity: ProblemReportSeverity = .medium,
        title: String = "",
        description: String = ""
    ) {
        self.clientRequestID = clientRequestID
        self.venueID = venueID
        self.cabinetID = cabinetID
        self.category = category
        self.severity = severity
        self.title = title
        self.description = description
    }

    public func validate() -> String? {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDesc = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !UUIDValidator.isValid(clientRequestID) {
            return "Invalid idempotency key."
        }
        if !UUIDValidator.isValid(venueID) {
            return "Invalid venue identifier."
        }
        if let cabinetID, !UUIDValidator.isValid(cabinetID) {
            return "Invalid cabinet identifier."
        }
        if !(3...160).contains(trimmedTitle.count) {
            return "Title must be between 3 and 160 characters."
        }
        if !(5...2000).contains(trimmedDesc.count) {
            return "Description must be between 5 and 2,000 characters."
        }
        return nil
    }
}

public struct ProblemReportRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let venueID: String
    public let cabinetID: String?
    public let reporterID: String?
    public let category: ProblemReportCategory
    public let severity: ProblemReportSeverity
    public let title: String
    public let description: String
    public let status: ProblemReportStatus
    public let resolutionNote: String?
    public let resolvedAt: String?
    public let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case venueID = "venue_id"
        case cabinetID = "cabinet_id"
        case reporterID = "reporter_id"
        case category
        case severity
        case title
        case description
        case status
        case resolutionNote = "resolution_note"
        case resolvedAt = "resolved_at"
        case createdAt = "created_at"
    }

    public init(
        id: String,
        venueID: String,
        cabinetID: String? = nil,
        reporterID: String? = nil,
        category: ProblemReportCategory,
        severity: ProblemReportSeverity,
        title: String,
        description: String,
        status: ProblemReportStatus = .open,
        resolutionNote: String? = nil,
        resolvedAt: String? = nil,
        createdAt: String
    ) {
        self.id = id
        self.venueID = venueID
        self.cabinetID = cabinetID
        self.reporterID = reporterID
        self.category = category
        self.severity = severity
        self.title = title
        self.description = description
        self.status = status
        self.resolutionNote = resolutionNote
        self.resolvedAt = resolvedAt
        self.createdAt = createdAt
    }
}

public enum VenueChangeRequestType: String, CaseIterable, Codable, Equatable, Sendable {
    case createVenue = "create_venue"
    case updateVenue = "update_venue"
    case cabinetChange = "cabinet_change"

    public var label: String {
        switch self {
        case .createVenue: "New arcade"
        case .updateVenue: "Venue details"
        case .cabinetChange: "Cabinet lineup"
        }
    }
}

public enum VenueChangeRequestStatus: String, CaseIterable, Codable, Equatable, Sendable {
    case pending
    case approved
    case rejected

    public var label: String {
        switch self {
        case .pending: "Pending review"
        case .approved: "Approved"
        case .rejected: "Rejected"
        }
    }
}

public struct VenueChangePayload: Codable, Equatable, Sendable {
    public var name: String?
    public var address: String?
    public var city: String?
    public var region: String?
    public var countryCode: String?
    public var lat: Double?
    public var lng: Double?
    public var hoursText: String?
    public var websiteURL: String?
    public var notes: String?
    public var status: String?

    enum CodingKeys: String, CodingKey {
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
    }

    public init(
        name: String? = nil,
        address: String? = nil,
        city: String? = nil,
        region: String? = nil,
        countryCode: String? = nil,
        lat: Double? = nil,
        lng: Double? = nil,
        hoursText: String? = nil,
        websiteURL: String? = nil,
        notes: String? = nil,
        status: String? = nil
    ) {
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
    }

    public var hasAnyField: Bool {
        let strings = [name, address, city, region, countryCode, hoursText, websiteURL, notes, status]
        let hasString = strings.contains { value in
            guard let value else { return false }
            return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return hasString || lat != nil || lng != nil
    }

    public func normalized() -> VenueChangePayload {
        func clean(_ value: String?) -> String? {
            guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty else {
                return nil
            }
            return trimmed
        }
        return VenueChangePayload(
            name: clean(name),
            address: clean(address),
            city: clean(city),
            region: clean(region),
            countryCode: clean(countryCode)?.uppercased(),
            lat: lat,
            lng: lng,
            hoursText: clean(hoursText),
            websiteURL: clean(websiteURL),
            notes: clean(notes),
            status: clean(status)?.lowercased()
        )
    }
}

public struct VenueChangeRequestDraft: Equatable, Sendable {
    public var clientRequestID: String
    public var requestType: VenueChangeRequestType
    public var venueID: String?
    public var reason: String
    public var payload: VenueChangePayload

    public init(
        clientRequestID: String = UUIDValidator.newID(),
        requestType: VenueChangeRequestType = .updateVenue,
        venueID: String? = nil,
        reason: String = "",
        payload: VenueChangePayload = VenueChangePayload()
    ) {
        self.clientRequestID = clientRequestID
        self.requestType = requestType
        self.venueID = venueID
        self.reason = reason
        self.payload = payload
    }

    public func validate() -> String? {
        let trimmedReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let norm = payload.normalized()
        if !UUIDValidator.isValid(clientRequestID) {
            return "Invalid idempotency key."
        }
        if !(3...1000).contains(trimmedReason.count) {
            return "Reason must be between 3 and 1,000 characters."
        }
        if requestType == .createVenue && venueID != nil {
            return "New venue requests must not specify an existing venue ID."
        }
        if requestType != .createVenue && !UUIDValidator.isValid(venueID) {
            return "Venue update requests require a valid venue ID."
        }
        if !norm.hasAnyField {
            return "Include at least one proposed field change."
        }
        if let encoded = try? JSONEncoder().encode(norm), encoded.count > 65_536 {
            return "Change payload exceeds the 64 KB server limit."
        }
        return validateBoundsAndCreate(norm)
    }

    private func validateBoundsAndCreate(_ norm: VenueChangePayload) -> String? {
        if let lat = norm.lat, (!lat.isFinite || !(-90.0...90.0).contains(lat)) {
            return "Latitude/longitude coordinates are out of range."
        }
        if let lng = norm.lng, (!lng.isFinite || !(-180.0...180.0).contains(lng)) {
            return "Latitude/longitude coordinates are out of range."
        }
        if let country = norm.countryCode {
            let validCountry = country.count == 2 && country.allSatisfy { $0.isASCII && $0.isLetter && $0.isUppercase }
            if !validCountry {
                return "Country code must be a 2-letter ISO code (e.g. JP, VN, US)."
            }
        }
        if requestType == .createVenue {
            let complete = norm.name != nil && norm.address != nil && norm.city != nil
                && norm.countryCode != nil && norm.lat != nil && norm.lng != nil
            if !complete {
                return "New venue requests require name, address, city, country code, and coordinates."
            }
        }
        return nil
    }
}

public struct VenueChangeRequestRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let requestType: VenueChangeRequestType
    public let venueID: String?
    public let reason: String
    public let status: VenueChangeRequestStatus
    public let reviewNote: String?
    public let reviewedAt: String?
    public let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case requestType = "request_type"
        case venueID = "venue_id"
        case reason
        case status
        case reviewNote = "review_note"
        case reviewedAt = "reviewed_at"
        case createdAt = "created_at"
    }

    public init(
        id: String,
        requestType: VenueChangeRequestType,
        venueID: String? = nil,
        reason: String,
        status: VenueChangeRequestStatus = .pending,
        reviewNote: String? = nil,
        reviewedAt: String? = nil,
        createdAt: String
    ) {
        self.id = id
        self.requestType = requestType
        self.venueID = venueID
        self.reason = reason
        self.status = status
        self.reviewNote = reviewNote
        self.reviewedAt = reviewedAt
        self.createdAt = createdAt
    }
}

public struct CabinetConfirmationResult: Equatable, Sendable {
    public let cabinetID: String
    public let confirmedAt: String

    public init(cabinetID: String, confirmedAt: String) {
        self.cabinetID = cabinetID
        self.confirmedAt = confirmedAt
    }
}
