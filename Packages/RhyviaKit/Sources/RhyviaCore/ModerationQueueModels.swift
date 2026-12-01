import Foundation

public struct ForumThreadModerationPatch: Equatable, Sendable {
    public let isPinned: Bool?
    public let isLocked: Bool?
    public let isHidden: Bool?

    public init(isPinned: Bool? = nil, isLocked: Bool? = nil, isHidden: Bool? = nil) {
        self.isPinned = isPinned
        self.isLocked = isLocked
        self.isHidden = isHidden
    }

    public var hasChanges: Bool {
        isPinned != nil || isLocked != nil || isHidden != nil
    }
}

public struct ForumThreadModerationResult: Equatable, Sendable {
    public let id: String
    public let isPinned: Bool
    public let isLocked: Bool
    public let isHidden: Bool

    public init(id: String, isPinned: Bool, isLocked: Bool, isHidden: Bool) {
        self.id = id
        self.isPinned = isPinned
        self.isLocked = isLocked
        self.isHidden = isHidden
    }
}

public struct ForumPostModerationResult: Equatable, Sendable {
    public let id: String
    public let isHidden: Bool

    public init(id: String, isHidden: Bool) {
        self.id = id
        self.isHidden = isHidden
    }
}

public struct ModerationVenueRequestItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let requestType: VenueChangeRequestType
    public let venueID: String?
    public let venueName: String?
    public let venueCity: String?
    public let submitterUsername: String?
    public let reason: String
    public let status: VenueChangeRequestStatus
    public let reviewNote: String?
    public let createdAt: String
    public let reviewedAt: String?

    public init(
        id: String,
        requestType: VenueChangeRequestType,
        venueID: String?,
        venueName: String?,
        venueCity: String?,
        submitterUsername: String?,
        reason: String,
        status: VenueChangeRequestStatus,
        reviewNote: String?,
        createdAt: String,
        reviewedAt: String? = nil
    ) {
        self.id = id
        self.requestType = requestType
        self.venueID = venueID
        self.venueName = venueName
        self.venueCity = venueCity
        self.submitterUsername = submitterUsername
        self.reason = reason
        self.status = status
        self.reviewNote = reviewNote
        self.createdAt = createdAt
        self.reviewedAt = reviewedAt
    }
}

public struct ModerationProblemReportItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let venueID: String
    public let venueName: String?
    public let cabinetID: String?
    public let cabinetLabel: String?
    public let cabinetCondition: String?
    public let reporterUsername: String?
    public let category: ProblemReportCategory
    public let severity: ProblemReportSeverity
    public let title: String
    public let description: String
    public let status: ProblemReportStatus
    public let resolutionNote: String?
    public let createdAt: String
    public let resolvedAt: String?

    public init(
        id: String,
        venueID: String,
        venueName: String?,
        cabinetID: String?,
        cabinetLabel: String?,
        cabinetCondition: String?,
        reporterUsername: String?,
        category: ProblemReportCategory,
        severity: ProblemReportSeverity,
        title: String,
        description: String,
        status: ProblemReportStatus,
        resolutionNote: String?,
        createdAt: String,
        resolvedAt: String? = nil
    ) {
        self.id = id
        self.venueID = venueID
        self.venueName = venueName
        self.cabinetID = cabinetID
        self.cabinetLabel = cabinetLabel
        self.cabinetCondition = cabinetCondition
        self.reporterUsername = reporterUsername
        self.category = category
        self.severity = severity
        self.title = title
        self.description = description
        self.status = status
        self.resolutionNote = resolutionNote
        self.createdAt = createdAt
        self.resolvedAt = resolvedAt
    }
}

public struct ModerationContentFlagItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let targetType: AbuseReportTargetType
    public let targetID: String
    public let reporterUsername: String?
    public let reason: String
    public let status: ContentFlagStatus
    public let createdAt: String
    public let resolvedAt: String?

    public init(
        id: String,
        targetType: AbuseReportTargetType,
        targetID: String,
        reporterUsername: String?,
        reason: String,
        status: ContentFlagStatus,
        createdAt: String,
        resolvedAt: String? = nil
    ) {
        self.id = id
        self.targetType = targetType
        self.targetID = targetID
        self.reporterUsername = reporterUsername
        self.reason = reason
        self.status = status
        self.createdAt = createdAt
        self.resolvedAt = resolvedAt
    }
}

public struct ModerationAuditEntry: Identifiable, Equatable, Sendable {
    public let id: String
    public let source: ModerationAuditSource
    public let actionLabel: String
    public let summary: String
    public let actorLabel: String
    public let occurredAt: String

    public init(
        id: String,
        source: ModerationAuditSource,
        actionLabel: String,
        summary: String,
        actorLabel: String,
        occurredAt: String
    ) {
        self.id = id
        self.source = source
        self.actionLabel = actionLabel
        self.summary = summary
        self.actorLabel = actorLabel
        self.occurredAt = occurredAt
    }
}

public enum ModerationTransitionValidator {
    public static let minReviewNoteLength = 3
    public static let maxReviewNoteLength = 1000

    public static func validateVenueRequestTransition(
        currentStatus: String,
        action: String,
        note: String
    ) -> String? {
        if currentStatus.lowercased() != "pending" {
            return "This request has already been reviewed."
        }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count > maxReviewNoteLength {
            return "Review note must be at most \(maxReviewNoteLength) characters."
        }
        if action.lowercased() == "reject" && trimmed.count < minReviewNoteLength {
            return "Provide a rejection reason of at least \(minReviewNoteLength) characters."
        }
        return nil
    }

    public static func validateProblemReportTransition(targetStatus: String, note: String) -> String? {
        let allowed: Set<String> = ["open", "acknowledged", "resolved", "dismissed"]
        if !allowed.contains(targetStatus.lowercased()) {
            return "Unsupported problem report status."
        }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count > maxReviewNoteLength {
            return "Resolution note must be at most \(maxReviewNoteLength) characters."
        }
        return nil
    }

    public static func validateContentFlagTransition(currentStatus: String, targetStatus: String) -> String? {
        if currentStatus.lowercased() != "open" {
            return "This abuse report has already been resolved."
        }
        let normalized = targetStatus.lowercased()
        if normalized != "resolved" && normalized != "dismissed" {
            return "Unsupported content flag resolution status."
        }
        return nil
    }

    public static func isStaleRevisionConflict(_ error: AppError) -> Bool {
        error.code == .conflict && error.message.localizedCaseInsensitiveContains("Force Apply")
    }
}
