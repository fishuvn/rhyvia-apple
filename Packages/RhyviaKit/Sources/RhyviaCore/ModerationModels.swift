import Foundation

public enum AbuseReportTargetType: String, Codable, CaseIterable, Equatable, Sendable {
    case thread
    case post
    case problemReport = "problem_report"

    public var label: String {
        switch self {
        case .thread: return "Thread"
        case .post: return "Reply"
        case .problemReport: return "Problem Report"
        }
    }
}

public enum AbuseReportReasonCategory: String, CaseIterable, Identifiable, Equatable, Sendable {
    case spam
    case harassment
    case abuse
    case misinformation
    case other

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .spam: return "Spam or advertising"
        case .harassment: return "Harassment"
        case .abuse: return "Abusive content"
        case .misinformation: return "Misleading info"
        case .other: return "Other issue"
        }
    }

    public var defaultSummary: String {
        switch self {
        case .spam: return "Spam or commercial promotion"
        case .harassment: return "Harassment or personal attack"
        case .abuse: return "Abusive or harmful content"
        case .misinformation: return "Misleading arcade or venue info"
        case .other: return ""
        }
    }

    public static func fromAPIValue(_ raw: String) -> AbuseReportReasonCategory {
        AbuseReportReasonCategory(rawValue: raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) ?? .other
    }
}

public enum ContentFlagStatus: String, Codable, CaseIterable, Equatable, Sendable {
    case open
    case resolved
    case dismissed

    public var label: String {
        switch self {
        case .open: return "Open"
        case .resolved: return "Resolved"
        case .dismissed: return "Dismissed"
        }
    }
}

public enum ModerationAuditSource: String, Equatable, Sendable {
    case venueRevision = "Venue Revision"
    case venueRequestReview = "Venue Request"
    case contentFlagResolution = "Abuse Flag"
    case problemReportResolution = "Problem Report"
}

public struct AccountSafetyCapabilities: Equatable, Sendable {
    public let isAuthenticated: Bool
    public let role: String?
    public let isBanned: Bool
    public let isOfflineStale: Bool
    public let canWriteCommunity: Bool
    public let canSubmitAbuseReport: Bool
    public let canAccessModeration: Bool
    public let canModerateForum: Bool
    public let canReviewQueues: Bool
    public let canReadModerationAudit: Bool

    public init(
        isAuthenticated: Bool = false,
        role: String? = nil,
        isBanned: Bool = false,
        isOfflineStale: Bool = false,
        canWriteCommunity: Bool = false,
        canSubmitAbuseReport: Bool = false,
        canAccessModeration: Bool = false,
        canModerateForum: Bool = false,
        canReviewQueues: Bool = false,
        canReadModerationAudit: Bool = false
    ) {
        self.isAuthenticated = isAuthenticated
        self.role = role
        self.isBanned = isBanned
        self.isOfflineStale = isOfflineStale
        self.canWriteCommunity = canWriteCommunity
        self.canSubmitAbuseReport = canSubmitAbuseReport
        self.canAccessModeration = canAccessModeration
        self.canModerateForum = canModerateForum
        self.canReviewQueues = canReviewQueues
        self.canReadModerationAudit = canReadModerationAudit
    }

    public var restrictionBanner: String? {
        if isBanned {
            return "Your account is currently suspended. Browsing remains available in read-only mode, "
                + "and community writes or moderation actions are disabled."
        }
        if isOfflineStale && (role == "moderator" || role == "admin") {
            return "Account permissions could not be verified online. Privileged moderation actions "
                + "remain disabled until reconnected."
        }
        return nil
    }
}

public enum AccountSafetyEvaluator {
    public static func evaluate(
        isAuthenticated: Bool,
        role: String?,
        isBanned: Bool,
        isOfflineStale: Bool
    ) -> AccountSafetyCapabilities {
        let normalizedRole = role?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let canMutate = isAuthenticated && !isBanned && !isOfflineStale
        let isActiveStaff = canMutate && (normalizedRole == "moderator" || normalizedRole == "admin")
        return AccountSafetyCapabilities(
            isAuthenticated: isAuthenticated,
            role: normalizedRole,
            isBanned: isBanned,
            isOfflineStale: isOfflineStale,
            canWriteCommunity: canMutate,
            canSubmitAbuseReport: canMutate,
            canAccessModeration: isActiveStaff,
            canModerateForum: isActiveStaff,
            canReviewQueues: isActiveStaff,
            canReadModerationAudit: isActiveStaff
        )
    }

    public static func fromProfile(
        _ profile: UserProfile?,
        isAuthenticated: Bool,
        isOfflineStale: Bool = false
    ) -> AccountSafetyCapabilities {
        evaluate(
            isAuthenticated: isAuthenticated && profile != nil,
            role: profile?.role,
            isBanned: profile?.isBanned == true,
            isOfflineStale: isOfflineStale
        )
    }
}

public struct AbuseReportDraft: Equatable, Sendable {
    public static let minReasonLength = 3
    public static let maxReasonLength = 500

    public let targetType: AbuseReportTargetType
    public let targetID: String
    public let targetAvailable: Bool
    public var reasonCategory: AbuseReportReasonCategory
    public var detail: String

    public init(
        targetType: AbuseReportTargetType,
        targetID: String,
        targetAvailable: Bool = true,
        reasonCategory: AbuseReportReasonCategory = .spam,
        detail: String = ""
    ) {
        self.targetType = targetType
        self.targetID = targetID
        self.targetAvailable = targetAvailable
        self.reasonCategory = reasonCategory
        self.detail = detail
    }

    public func buildReasonText() -> String {
        let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        if reasonCategory == .other { return trimmed }
        if trimmed.isEmpty { return reasonCategory.defaultSummary }
        return "\(reasonCategory.defaultSummary): \(trimmed)"
    }

    public func validate() -> String? {
        if !targetAvailable { return "This item is no longer available to report." }
        if !UUIDValidator.isValid(targetID) { return "Invalid report target." }
        let combined = buildReasonText()
        if combined.count < Self.minReasonLength {
            return "Provide at least \(Self.minReasonLength) characters explaining the issue."
        }
        if combined.count > Self.maxReasonLength {
            return "Report details must be at most \(Self.maxReasonLength) characters."
        }
        return nil
    }
}

public struct AbuseReportSubmissionResult: Equatable, Sendable {
    public let flagID: String?
    public let alreadyReported: Bool

    public init(flagID: String?, alreadyReported: Bool = false) {
        self.flagID = flagID
        self.alreadyReported = alreadyReported
    }
}
