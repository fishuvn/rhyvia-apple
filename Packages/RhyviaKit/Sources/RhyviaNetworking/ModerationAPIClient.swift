import Foundation
import RhyviaCore

public struct ProblemReportModerationUpdate: Equatable, Sendable {
    public let reportID: String
    public let status: ProblemReportStatus
    public let resolutionNote: String
    public let cabinetCondition: CabinetCondition?
    public let cabinetConditionNote: String?
    public let autoRestoreCabinet: Bool

    public init(
        reportID: String,
        status: ProblemReportStatus,
        resolutionNote: String = "",
        cabinetCondition: CabinetCondition? = nil,
        cabinetConditionNote: String? = nil,
        autoRestoreCabinet: Bool = false
    ) {
        self.reportID = reportID
        self.status = status
        self.resolutionNote = resolutionNote
        self.cabinetCondition = cabinetCondition
        self.cabinetConditionNote = cabinetConditionNote
        self.autoRestoreCabinet = autoRestoreCabinet
    }
}

public protocol ModerationRemoteDataSource: Sendable {
    func submitAbuseReport(
        accessToken: String,
        reporterID: String,
        draft: AbuseReportDraft
    ) async -> Result<AbuseReportSubmissionResult, AppError>

    func fetchOpenVenueRequests(
        accessToken: String,
        limit: Int
    ) async -> Result<[ModerationVenueRequestItem], AppError>

    func approveVenueRequest(
        accessToken: String,
        requestID: String,
        reviewNote: String,
        markVerified: Bool,
        forceApply: Bool
    ) async -> Result<String, AppError>

    func rejectVenueRequest(
        accessToken: String,
        requestID: String,
        reviewNote: String
    ) async -> Result<Void, AppError>

    func fetchOpenProblemReports(
        accessToken: String,
        limit: Int
    ) async -> Result<[ModerationProblemReportItem], AppError>

    func updateProblemReport(
        accessToken: String,
        update: ProblemReportModerationUpdate
    ) async -> Result<Void, AppError>

    func fetchOpenContentFlags(
        accessToken: String,
        limit: Int
    ) async -> Result<[ModerationContentFlagItem], AppError>

    func resolveContentFlag(
        accessToken: String,
        flagID: String,
        status: ContentFlagStatus,
        hideTarget: Bool
    ) async -> Result<Void, AppError>

    func moderateForumThread(
        accessToken: String,
        threadID: String,
        patch: ForumThreadModerationPatch
    ) async -> Result<ForumThreadModerationResult, AppError>

    func moderateForumPost(
        accessToken: String,
        postID: String,
        isHidden: Bool
    ) async -> Result<ForumPostModerationResult, AppError>

    func fetchModerationAuditHistory(
        accessToken: String,
        limit: Int
    ) async -> Result<[ModerationAuditEntry], AppError>
}

public struct ModerationAPIClient: ModerationRemoteDataSource, Sendable {
    static let venueRequestSelect =
        "id,request_type,venue_id,reason,status,review_note,created_at,reviewed_at,"
        + "submitter:profiles!venue_change_requests_submitted_by_fkey(username),venues(name,city)"
    static let problemReportSelect =
        "id,venue_id,cabinet_id,category,severity,title,description,status,resolution_note,created_at,resolved_at,"
        + "reporter:profiles!problem_reports_reporter_id_fkey(username),venues(name),venue_cabinets(label,condition)"
    static let contentFlagSelect =
        "id,target_type,target_id,reason,status,created_at,resolved_at,"
        + "reporter:profiles!content_flags_reporter_id_fkey(username)"

    let loader: any HTTPDataLoader
    let environment: RhyviaEnvironment
    let appVersion: String

    public init(
        loader: any HTTPDataLoader = URLSession.shared,
        environment: RhyviaEnvironment,
        appVersion: String
    ) {
        self.loader = loader
        self.environment = environment
        self.appVersion = appVersion
    }

    public func submitAbuseReport(
        accessToken: String,
        reporterID: String,
        draft: AbuseReportDraft
    ) async -> Result<AbuseReportSubmissionResult, AppError> {
        if let err = draft.validate() {
            return .failure(AppError(code: .validationError, message: err, retryable: false))
        }
        guard UUIDValidator.isValid(reporterID) else {
            return .failure(AppError(code: .unauthenticated, message: "Sign in to submit a report.", retryable: false))
        }
        guard let url = environment.supabaseRestTableURL("content_flags") else { return unconfiguredFailure() }
        let payload = ContentFlagInsertPayload(
            reporterID: reporterID,
            targetType: draft.targetType.rawValue,
            targetID: draft.targetID,
            reason: draft.buildReasonText(),
            status: ContentFlagStatus.open.rawValue
        )
        var req = makeAuthRequest(url: url, method: "POST", accessToken: accessToken, body: payload)
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")
        let result: Result<AbuseReportSubmissionResult, AppError> = await execute(req, fallback: "abuse report") {
            let created = (try? JSONDecoder().decode([ModIDOnlyDTO].self, from: $0))?.first
            return .success(AbuseReportSubmissionResult(flagID: created?.id, alreadyReported: false))
        }
        if case .failure(let err) = result, err.code == .conflict {
            let duplicate = AppError(
                code: .conflict,
                message: "You already have an open report on this item.",
                retryable: false
            )
            return .failure(duplicate)
        }
        return result
    }

    public func fetchOpenVenueRequests(
        accessToken: String,
        limit: Int = 50
    ) async -> Result<[ModerationVenueRequestItem], AppError> {
        guard let baseURL = environment.supabaseRestTableURL("venue_change_requests") else {
            return unconfiguredFailure()
        }
        let query = [
            URLQueryItem(name: "select", value: Self.venueRequestSelect),
            URLQueryItem(name: "status", value: "eq.pending"),
            URLQueryItem(name: "order", value: "created_at.asc"),
            URLQueryItem(name: "limit", value: String(min(max(limit, 1), 50)))
        ]
        guard let url = buildURL(baseURL, queryItems: query) else { return invalidURLFailure() }
        let req = makeAuthRequest(url: url, method: "GET", accessToken: accessToken)
        return await execute(req, fallback: "venue requests") { data in
            guard let rows = try? JSONDecoder().decode([ModVenueRequestDTO].self, from: data) else {
                return .failure(AppError(code: .unavailable, message: "Malformed venue requests response."))
            }
            return .success(rows.map { $0.toDomain() })
        }
    }

    public func approveVenueRequest(
        accessToken: String,
        requestID: String,
        reviewNote: String = "",
        markVerified: Bool = false,
        forceApply: Bool = false
    ) async -> Result<String, AppError> {
        guard UUIDValidator.isValid(requestID) else {
            return .failure(AppError(code: .validationError, message: "Invalid request ID.", retryable: false))
        }
        guard let url = environment.supabaseRPCURL("approve_venue_change_request") else {
            return unconfiguredFailure()
        }
        let trimmedNote = reviewNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let payload = ApproveVenueRequestPayload(
            requestID: requestID,
            reviewNote: trimmedNote.isEmpty ? nil : trimmedNote,
            markVerified: markVerified,
            forceApply: forceApply
        )
        let req = makeAuthRequest(url: url, method: "POST", accessToken: accessToken, body: payload)
        return await execute(req, fallback: "approve venue request") { data in
            let text = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return .success(text.trimmingCharacters(in: CharacterSet(charactersIn: "\"")))
        }
    }

    public func rejectVenueRequest(
        accessToken: String,
        requestID: String,
        reviewNote: String
    ) async -> Result<Void, AppError> {
        guard UUIDValidator.isValid(requestID) else {
            return .failure(AppError(code: .validationError, message: "Invalid request ID.", retryable: false))
        }
        if let err = ModerationTransitionValidator.validateVenueRequestTransition(
            currentStatus: "pending",
            action: "reject",
            note: reviewNote
        ) {
            return .failure(AppError(code: .validationError, message: err, retryable: false))
        }
        guard let url = environment.supabaseRPCURL("reject_venue_change_request") else {
            return unconfiguredFailure()
        }
        let payload = RejectVenueRequestPayload(
            requestID: requestID,
            reviewNote: reviewNote.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        let req = makeAuthRequest(url: url, method: "POST", accessToken: accessToken, body: payload)
        return await execute(req, fallback: "reject venue request") { _ in .success(()) }
    }

    public func fetchOpenProblemReports(
        accessToken: String,
        limit: Int = 50
    ) async -> Result<[ModerationProblemReportItem], AppError> {
        guard let baseURL = environment.supabaseRestTableURL("problem_reports") else { return unconfiguredFailure() }
        let query = [
            URLQueryItem(name: "select", value: Self.problemReportSelect),
            URLQueryItem(name: "status", value: "in.(open,acknowledged)"),
            URLQueryItem(name: "order", value: "created_at.desc"),
            URLQueryItem(name: "limit", value: String(min(max(limit, 1), 50)))
        ]
        guard let url = buildURL(baseURL, queryItems: query) else { return invalidURLFailure() }
        let req = makeAuthRequest(url: url, method: "GET", accessToken: accessToken)
        return await execute(req, fallback: "problem reports") { data in
            guard let rows = try? JSONDecoder().decode([ModProblemReportDTO].self, from: data) else {
                return .failure(AppError(code: .unavailable, message: "Malformed problem reports response."))
            }
            return .success(rows.map { $0.toDomain() })
        }
    }

    public func updateProblemReport(
        accessToken: String,
        update: ProblemReportModerationUpdate
    ) async -> Result<Void, AppError> {
        guard UUIDValidator.isValid(update.reportID) else {
            return .failure(AppError(code: .validationError, message: "Invalid report ID.", retryable: false))
        }
        if let err = ModerationTransitionValidator.validateProblemReportTransition(
            targetStatus: update.status.rawValue,
            note: update.resolutionNote
        ) {
            return .failure(AppError(code: .validationError, message: err, retryable: false))
        }
        guard let url = environment.supabaseRPCURL("mod_update_problem_report") else { return unconfiguredFailure() }
        let trimmedNote = update.resolutionNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCabNote = update.cabinetConditionNote?.trimmingCharacters(in: .whitespacesAndNewlines)
        let payload = ModUpdateProblemReportPayload(
            reportID: update.reportID,
            status: update.status.rawValue,
            resolutionNote: trimmedNote.isEmpty ? nil : trimmedNote,
            cabinetCondition: update.cabinetCondition?.rawValue,
            cabinetConditionNote: (trimmedCabNote?.isEmpty == false) ? trimmedCabNote : nil,
            autoRestoreCabinet: update.autoRestoreCabinet
        )
        let req = makeAuthRequest(url: url, method: "POST", accessToken: accessToken, body: payload)
        return await execute(req, fallback: "update problem report") { _ in .success(()) }
    }
}
