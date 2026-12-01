import Foundation
import RhyviaCore

struct ContentFlagInsertPayload: Encodable {
    let reporterID: String
    let targetType: String
    let targetID: String
    let reason: String
    let status: String

    enum CodingKeys: String, CodingKey {
        case reporterID = "reporter_id"
        case targetType = "target_type"
        case targetID = "target_id"
        case reason
        case status
    }
}

struct ApproveVenueRequestPayload: Encodable {
    let requestID: String
    let reviewNote: String?
    let markVerified: Bool
    let forceApply: Bool

    enum CodingKeys: String, CodingKey {
        case requestID = "p_request_id"
        case reviewNote = "p_review_note"
        case markVerified = "p_mark_verified"
        case forceApply = "p_force_apply"
    }
}

struct RejectVenueRequestPayload: Encodable {
    let requestID: String
    let reviewNote: String

    enum CodingKeys: String, CodingKey {
        case requestID = "p_request_id"
        case reviewNote = "p_review_note"
    }
}

struct ModUpdateProblemReportPayload: Encodable {
    let reportID: String
    let status: String
    let resolutionNote: String?
    let cabinetCondition: String?
    let cabinetConditionNote: String?
    let autoRestoreCabinet: Bool

    enum CodingKeys: String, CodingKey {
        case reportID = "p_report_id"
        case status = "p_status"
        case resolutionNote = "p_resolution_note"
        case cabinetCondition = "p_cabinet_condition"
        case cabinetConditionNote = "p_cabinet_condition_note"
        case autoRestoreCabinet = "p_auto_restore_cabinet"
    }
}

struct ModResolveFlagPayload: Encodable {
    let flagID: String
    let status: String
    let hideTarget: Bool

    enum CodingKeys: String, CodingKey {
        case flagID = "p_flag_id"
        case status = "p_status"
        case hideTarget = "p_hide_target"
    }
}

struct ThreadModerationPatchPayload: Encodable {
    let isPinned: Bool?
    let isLocked: Bool?
    let isHidden: Bool?

    enum CodingKeys: String, CodingKey {
        case isPinned = "is_pinned"
        case isLocked = "is_locked"
        case isHidden = "is_hidden"
    }
}

struct PostModerationPatchPayload: Encodable {
    let isHidden: Bool

    enum CodingKeys: String, CodingKey {
        case isHidden = "is_hidden"
    }
}

struct ModIDOnlyDTO: Decodable {
    let id: String
}

struct ModUsernameJoinDTO: Decodable {
    let username: String?
}

struct ModVenueJoinDTO: Decodable {
    let name: String?
    let city: String?
}

struct ModCabinetJoinDTO: Decodable {
    let label: String?
    let condition: String?
}

struct ModVenueRequestDTO: Decodable {
    let id: String
    let requestType: VenueChangeRequestType
    let venueID: String?
    let reason: String
    let status: VenueChangeRequestStatus
    let reviewNote: String?
    let createdAt: String
    let reviewedAt: String?
    let submitter: ModUsernameJoinDTO?
    let venues: ModVenueJoinDTO?

    enum CodingKeys: String, CodingKey {
        case id, reason, status, submitter, venues
        case requestType = "request_type"
        case venueID = "venue_id"
        case reviewNote = "review_note"
        case createdAt = "created_at"
        case reviewedAt = "reviewed_at"
    }

    func toDomain() -> ModerationVenueRequestItem {
        ModerationVenueRequestItem(
            id: id,
            requestType: requestType,
            venueID: venueID,
            venueName: venues?.name,
            venueCity: venues?.city,
            submitterUsername: submitter?.username,
            reason: reason,
            status: status,
            reviewNote: reviewNote,
            createdAt: createdAt,
            reviewedAt: reviewedAt
        )
    }
}

struct ModProblemReportDTO: Decodable {
    let id: String
    let venueID: String
    let cabinetID: String?
    let category: ProblemReportCategory
    let severity: ProblemReportSeverity
    let title: String
    let description: String
    let status: ProblemReportStatus
    let resolutionNote: String?
    let createdAt: String
    let resolvedAt: String?
    let reporter: ModUsernameJoinDTO?
    let venues: ModVenueJoinDTO?
    let venueCabinets: ModCabinetJoinDTO?

    enum CodingKeys: String, CodingKey {
        case id, category, severity, title, description, status, reporter, venues
        case venueID = "venue_id"
        case cabinetID = "cabinet_id"
        case resolutionNote = "resolution_note"
        case createdAt = "created_at"
        case resolvedAt = "resolved_at"
        case venueCabinets = "venue_cabinets"
    }

    func toDomain() -> ModerationProblemReportItem {
        ModerationProblemReportItem(
            id: id,
            venueID: venueID,
            venueName: venues?.name,
            cabinetID: cabinetID,
            cabinetLabel: venueCabinets?.label,
            cabinetCondition: venueCabinets?.condition,
            reporterUsername: reporter?.username,
            category: category,
            severity: severity,
            title: title,
            description: description,
            status: status,
            resolutionNote: resolutionNote,
            createdAt: createdAt,
            resolvedAt: resolvedAt
        )
    }
}

struct ModContentFlagDTO: Decodable {
    let id: String
    let targetType: AbuseReportTargetType
    let targetID: String
    let reason: String
    let status: ContentFlagStatus
    let createdAt: String
    let resolvedAt: String?
    let reporter: ModUsernameJoinDTO?

    enum CodingKeys: String, CodingKey {
        case id, reason, status, reporter
        case targetType = "target_type"
        case targetID = "target_id"
        case createdAt = "created_at"
        case resolvedAt = "resolved_at"
    }

    func toDomain() -> ModerationContentFlagItem {
        ModerationContentFlagItem(
            id: id,
            targetType: targetType,
            targetID: targetID,
            reporterUsername: reporter?.username,
            reason: reason,
            status: status,
            createdAt: createdAt,
            resolvedAt: resolvedAt
        )
    }
}

struct ForumThreadStateDTO: Decodable {
    let id: String
    let isPinned: Bool
    let isLocked: Bool
    let isHidden: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case isPinned = "is_pinned"
        case isLocked = "is_locked"
        case isHidden = "is_hidden"
    }
}

struct ForumPostStateDTO: Decodable {
    let id: String
    let isHidden: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case isHidden = "is_hidden"
    }
}

struct AuditVenueRevisionDTO: Decodable {
    let id: String
    let action: String
    let summary: String
    let createdAt: String
    let approver: ModUsernameJoinDTO?

    enum CodingKeys: String, CodingKey {
        case id, action, summary, approver
        case createdAt = "created_at"
    }

    func toAuditEntry() -> ModerationAuditEntry {
        let actor = approver?.username.map { "@\($0)" } ?? "System"
        return ModerationAuditEntry(
            id: "rev-\(id)",
            source: .venueRevision,
            actionLabel: action.replacingOccurrences(of: "_", with: " "),
            summary: summary,
            actorLabel: actor,
            occurredAt: createdAt
        )
    }
}

struct AuditFlagResolutionDTO: Decodable {
    let id: String
    let targetType: String
    let status: String
    let resolvedAt: String?
    let createdAt: String
    let resolver: ModUsernameJoinDTO?

    enum CodingKeys: String, CodingKey {
        case id, status, resolver
        case targetType = "target_type"
        case resolvedAt = "resolved_at"
        case createdAt = "created_at"
    }

    func toAuditEntry() -> ModerationAuditEntry {
        let actor = resolver?.username.map { "@\($0)" } ?? "Moderator"
        return ModerationAuditEntry(
            id: "flag-\(id)",
            source: .contentFlagResolution,
            actionLabel: "flag \(status)",
            summary: "Resolved abuse flag on \(targetType)",
            actorLabel: actor,
            occurredAt: resolvedAt ?? createdAt
        )
    }
}
