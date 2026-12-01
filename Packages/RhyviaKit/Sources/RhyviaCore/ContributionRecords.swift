import Foundation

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
