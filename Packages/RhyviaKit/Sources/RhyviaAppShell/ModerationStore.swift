import Foundation
import Observation
import RhyviaAuth
import RhyviaCore
import RhyviaNetworking

@MainActor
@Observable
public final class ModerationStore {
    public private(set) var activeUserID: String?
    public private(set) var accountSafety = AccountSafetyCapabilities()
    public private(set) var isCheckingAuthority = false
    public var activeTab: ModerationQueueTab = .venueRequests
    public private(set) var venueRequests: [ModerationVenueRequestItem] = []
    public private(set) var problemReports: [ModerationProblemReportItem] = []
    public private(set) var contentFlags: [ModerationContentFlagItem] = []
    public private(set) var auditEntries: [ModerationAuditEntry] = []
    public private(set) var isLoadingQueues = false
    public private(set) var queueError: AppError?
    public private(set) var inFlightItemIDs: Set<String> = []
    public private(set) var actionState: ModerationActionState = .idle
    public var abuseReportDraft: AbuseReportDraft?
    public private(set) var abuseReportState: AbuseReportSubmissionState = .idle
    public private(set) var permissionRevokedBanner: String?

    let moderationRemote: any ModerationRemoteDataSource
    let profileRemote: any ProfileRemoteDataSource
    private let clock: @Sendable () -> TimeInterval
    private var sessionGeneration: UInt64 = 0

    public init(
        moderationRemote: any ModerationRemoteDataSource,
        profileRemote: any ProfileRemoteDataSource,
        clock: @escaping @Sendable () -> TimeInterval = { Date().timeIntervalSince1970 }
    ) {
        self.moderationRemote = moderationRemote
        self.profileRemote = profileRemote
        self.clock = clock
    }

    public func syncSession(_ session: StoredAuthSession?) {
        let nextUser = validSession(session)?.userID
        if activeUserID != nextUser {
            sessionGeneration &+= 1
            activeUserID = nextUser
            accountSafety = AccountSafetyCapabilities()
            clearModerationQueues()
            queueError = nil
            inFlightItemIDs = []
            actionState = .idle
            abuseReportDraft = nil
            abuseReportState = .idle
            permissionRevokedBanner = nil
        }
    }

    public func clearActionBanner() {
        actionState = .idle
    }

    @discardableResult
    public func refreshAuthority(session: StoredAuthSession?) async -> AccountSafetyCapabilities {
        syncSession(session)
        guard let valid = validSession(session) else {
            accountSafety = AccountSafetyCapabilities()
            isCheckingAuthority = false
            return accountSafety
        }
        let generation = sessionGeneration
        isCheckingAuthority = true
        let outcome = await profileRemote.fetchMyProfile(accessToken: valid.accessToken, userID: valid.userID)
        guard sessionGeneration == generation else { return accountSafety }
        let safety: AccountSafetyCapabilities
        switch outcome {
        case .success(let profile):
            safety = AccountSafetyEvaluator.fromProfile(profile, isAuthenticated: true, isOfflineStale: false)
        case .failure(let err):
            let banned = err.code == .suspended || accountSafety.isBanned
            safety = AccountSafetyEvaluator.evaluate(
                isAuthenticated: err.code != .unauthenticated,
                role: accountSafety.role,
                isBanned: banned,
                isOfflineStale: true
            )
        }
        accountSafety = safety
        isCheckingAuthority = false
        if !safety.canAccessModeration { clearModerationQueues() }
        return safety
    }

    public func loadQueues(session: StoredAuthSession?) async {
        let valid = validSession(session)
        let safety = await refreshAuthority(session: valid)
        guard let valid, safety.canAccessModeration else {
            let code: CanonicalErrorCode = valid == nil ? .unauthenticated : (safety.isBanned ? .suspended : .forbidden)
            let msg = safety.restrictionBanner ?? "Moderator or admin permissions are required to view queues."
            isLoadingQueues = false
            queueError = AppError(code: code, message: msg, retryable: false)
            return
        }
        let generation = sessionGeneration
        isLoadingQueues = true
        queueError = nil
        permissionRevokedBanner = nil

        async let venuesTask = moderationRemote.fetchOpenVenueRequests(accessToken: valid.accessToken, limit: 50)
        async let reportsTask = moderationRemote.fetchOpenProblemReports(accessToken: valid.accessToken, limit: 50)
        async let flagsTask = moderationRemote.fetchOpenContentFlags(accessToken: valid.accessToken, limit: 50)
        async let auditTask = moderationRemote.fetchModerationAuditHistory(accessToken: valid.accessToken, limit: 25)
        let (venuesRes, reportsRes, flagsRes, auditRes) = await (venuesTask, reportsTask, flagsTask, auditTask)
        guard sessionGeneration == generation else { return }

        if case .failure(let err) = venuesRes {
            finishQueueFailure(err)
            return
        }
        if case .failure(let err) = reportsRes {
            finishQueueFailure(err)
            return
        }
        if case .failure(let err) = flagsRes {
            finishQueueFailure(err)
            return
        }
        if case .failure(let err) = auditRes {
            finishQueueFailure(err)
            return
        }
        if case .success(let items) = venuesRes { venueRequests = items }
        if case .success(let items) = reportsRes { problemReports = items }
        if case .success(let items) = flagsRes { contentFlags = items }
        if case .success(let items) = auditRes { auditEntries = items }
        isLoadingQueues = false
    }

    public func startAbuseReport(_ draft: AbuseReportDraft) {
        abuseReportDraft = draft
        abuseReportState = .idle
    }

    public func dismissAbuseReport() {
        abuseReportDraft = nil
        abuseReportState = .idle
    }

    public func submitAbuseReport(session: StoredAuthSession?) async {
        guard let draft = abuseReportDraft else { return }
        let lockKey = "flag:\(draft.targetType.rawValue):\(draft.targetID)"
        guard !inFlightItemIDs.contains(lockKey) else { return }
        guard let session else {
            abuseReportState = .failed(AppError(code: .unauthenticated, message: "Sign in to submit a report."))
            return
        }
        if accountSafety.isBanned {
            abuseReportState = .failed(
                AppError(code: .suspended, message: "Suspended accounts cannot submit reports.")
            )
            return
        }
        if let err = draft.validate() {
            abuseReportState = .failed(AppError(code: .validationError, message: err))
            return
        }
        inFlightItemIDs.insert(lockKey)
        abuseReportState = .submitting
        let outcome = await moderationRemote.submitAbuseReport(
            accessToken: session.accessToken,
            reporterID: session.userID,
            draft: draft
        )
        inFlightItemIDs.remove(lockKey)
        switch outcome {
        case .success(let res):
            abuseReportState = .submitted(
                alreadyReported: res.alreadyReported,
                message: "Report submitted for moderator review. Content remains visible while moderators review it."
            )
        case .failure(let err):
            handleAuthorizationFailure(err)
            abuseReportState = .failed(err)
        }
    }
}

public extension ModerationStore {
    func approveVenueRequest(
        session: StoredAuthSession?,
        requestID: String,
        reviewNote: String = "",
        markVerified: Bool = false,
        forceApply: Bool = false
    ) async {
        guard let session, acquireModLock(session: session, itemKey: requestID) else { return }
        let outcome = await moderationRemote.approveVenueRequest(
            accessToken: session.accessToken,
            requestID: requestID,
            reviewNote: reviewNote,
            markVerified: markVerified,
            forceApply: forceApply
        )
        inFlightItemIDs.remove(requestID)
        switch outcome {
        case .success:
            actionState = .succeeded("Venue change request approved.")
            await loadQueues(session: session)
        case .failure(let err):
            handleAuthorizationFailure(err)
            if !forceApply && ModerationTransitionValidator.isStaleRevisionConflict(err) {
                actionState = .staleRevisionConflict(
                    requestID: requestID,
                    reviewNote: reviewNote,
                    markVerified: markVerified,
                    message: err.message
                )
            } else {
                actionState = .failed(err)
            }
        }
    }

    func rejectVenueRequest(session: StoredAuthSession?, requestID: String, reviewNote: String) async {
        if let err = ModerationTransitionValidator.validateVenueRequestTransition(
            currentStatus: "pending",
            action: "reject",
            note: reviewNote
        ) {
            actionState = .failed(AppError(code: .validationError, message: err))
            return
        }
        guard let session, acquireModLock(session: session, itemKey: requestID) else { return }
        let outcome = await moderationRemote.rejectVenueRequest(
            accessToken: session.accessToken,
            requestID: requestID,
            reviewNote: reviewNote
        )
        inFlightItemIDs.remove(requestID)
        switch outcome {
        case .success:
            actionState = .succeeded("Venue change request rejected.")
            await loadQueues(session: session)
        case .failure(let err):
            handleAuthorizationFailure(err)
            actionState = .failed(err)
        }
    }

    func updateProblemReport(session: StoredAuthSession?, update: ProblemReportModerationUpdate) async {
        guard let session, acquireModLock(session: session, itemKey: update.reportID) else { return }
        let outcome = await moderationRemote.updateProblemReport(accessToken: session.accessToken, update: update)
        inFlightItemIDs.remove(update.reportID)
        switch outcome {
        case .success:
            actionState = .succeeded("Problem report marked \(update.status.label).")
            await loadQueues(session: session)
        case .failure(let err):
            handleAuthorizationFailure(err)
            actionState = .failed(err)
        }
    }

    func resolveContentFlag(
        session: StoredAuthSession?,
        flagID: String,
        status: ContentFlagStatus,
        hideTarget: Bool
    ) async {
        guard let session, acquireModLock(session: session, itemKey: flagID) else { return }
        let outcome = await moderationRemote.resolveContentFlag(
            accessToken: session.accessToken,
            flagID: flagID,
            status: status,
            hideTarget: hideTarget
        )
        inFlightItemIDs.remove(flagID)
        switch outcome {
        case .success:
            let msg = hideTarget
                ? "Abuse report \(status.label.lowercased()) and target hidden."
                : "Abuse report marked \(status.label.lowercased())."
            actionState = .succeeded(msg)
            await loadQueues(session: session)
        case .failure(let err):
            handleAuthorizationFailure(err)
            actionState = .failed(err)
        }
    }

    func moderateForumThread(
        session: StoredAuthSession?,
        threadID: String,
        patch: ForumThreadModerationPatch
    ) async -> Result<ForumThreadModerationResult, AppError> {
        let key = "thread:\(threadID)"
        guard let session, acquireModLock(session: session, itemKey: key) else {
            return .failure(AppError(code: .forbidden, message: "Moderation unavailable."))
        }
        let outcome = await moderationRemote.moderateForumThread(
            accessToken: session.accessToken,
            threadID: threadID,
            patch: patch
        )
        inFlightItemIDs.remove(key)
        switch outcome {
        case .success:
            actionState = .succeeded("Thread state updated.")
        case .failure(let err):
            handleAuthorizationFailure(err)
            actionState = .failed(err)
        }
        return outcome
    }

    func moderateForumPost(
        session: StoredAuthSession?,
        postID: String,
        isHidden: Bool
    ) async -> Result<ForumPostModerationResult, AppError> {
        let key = "post:\(postID)"
        guard let session, acquireModLock(session: session, itemKey: key) else {
            return .failure(AppError(code: .forbidden, message: "Moderation unavailable."))
        }
        let outcome = await moderationRemote.moderateForumPost(
            accessToken: session.accessToken,
            postID: postID,
            isHidden: isHidden
        )
        inFlightItemIDs.remove(key)
        switch outcome {
        case .success(let res):
            actionState = .succeeded(res.isHidden ? "Reply hidden." : "Reply restored.")
        case .failure(let err):
            handleAuthorizationFailure(err)
            actionState = .failed(err)
        }
        return outcome
    }
}

private extension ModerationStore {
    func clearModerationQueues() {
        venueRequests = []
        problemReports = []
        contentFlags = []
        auditEntries = []
    }

    func finishQueueFailure(_ err: AppError) {
        handleAuthorizationFailure(err)
        isLoadingQueues = false
        queueError = err
    }

    func acquireModLock(session: StoredAuthSession?, itemKey: String) -> Bool {
        if inFlightItemIDs.contains(itemKey) { return false }
        guard session != nil, accountSafety.canAccessModeration else {
            let code: CanonicalErrorCode = accountSafety.isBanned ? .suspended : .forbidden
            actionState = .failed(AppError(code: code, message: "Moderator permissions are required."))
            return false
        }
        inFlightItemIDs.insert(itemKey)
        actionState = .working
        return true
    }

    func handleAuthorizationFailure(_ err: AppError) {
        if err.code == .suspended {
            let revoked = AccountSafetyEvaluator.evaluate(
                isAuthenticated: true,
                role: accountSafety.role,
                isBanned: true,
                isOfflineStale: false
            )
            accountSafety = revoked
            clearModerationQueues()
            permissionRevokedBanner = revoked.restrictionBanner
        } else if err.code == .forbidden && accountSafety.canAccessModeration {
            accountSafety = AccountSafetyEvaluator.evaluate(
                isAuthenticated: true,
                role: "user",
                isBanned: false,
                isOfflineStale: false
            )
            clearModerationQueues()
            permissionRevokedBanner = "Moderator permissions were revoked or expired. Moderation queues cleared."
        } else if err.code == .unauthenticated {
            accountSafety = AccountSafetyCapabilities()
            clearModerationQueues()
            permissionRevokedBanner = "Your session expired. Sign in again to continue."
        }
    }

    func validSession(_ session: StoredAuthSession?) -> StoredAuthSession? {
        guard let session, !session.isExpired(nowEpochSec: clock()) else { return nil }
        return session
    }
}
