import Foundation
import RhyviaCore

public enum ModerationQueueTab: String, CaseIterable, Identifiable, Sendable {
    case venueRequests = "Venue Queue"
    case problemReports = "Reports"
    case abuseFlags = "Abuse Flags"
    case auditHistory = "Audit"

    public var id: String { rawValue }
}

public enum ModerationActionState: Equatable, Sendable {
    case idle
    case working
    case succeeded(String)
    case staleRevisionConflict(requestID: String, reviewNote: String, markVerified: Bool, message: String)
    case failed(AppError)
}

public enum AbuseReportSubmissionState: Equatable, Sendable {
    case idle
    case submitting
    case submitted(alreadyReported: Bool, message: String)
    case failed(AppError)
}
