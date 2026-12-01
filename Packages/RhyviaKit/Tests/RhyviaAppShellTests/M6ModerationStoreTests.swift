import Foundation
import Testing
@testable import RhyviaAppShell
@testable import RhyviaAuth
@testable import RhyviaCore
@testable import RhyviaNetworking

private actor FakeM6ProfileRemote: ProfileRemoteDataSource {
    var outcome: Result<UserProfile, AppError>

    init(outcome: Result<UserProfile, AppError>) {
        self.outcome = outcome
    }

    func setOutcome(_ next: Result<UserProfile, AppError>) {
        outcome = next
    }

    func fetchMyProfile(accessToken: String, userID: String) async -> Result<UserProfile, AppError> { outcome }

    func updateMyProfile(
        accessToken: String,
        userID: String,
        draft: ProfileEditDraft
    ) async -> Result<UserProfile, AppError> { outcome }
}

private actor FakeM6ModerationRemote: ModerationRemoteDataSource {
    var approveOutcome: Result<String, AppError> = .success("22222222-2222-4222-8222-222222222222")
    var flagSubmitOutcome: Result<AbuseReportSubmissionResult, AppError> = .success(
        AbuseReportSubmissionResult(flagID: "99999999-9999-4999-8999-999999999999")
    )
    var modThreadOutcome: Result<ForumThreadModerationResult, AppError> = .success(
        ForumThreadModerationResult(
            id: "33333333-3333-4333-8333-333333333333",
            isPinned: true,
            isLocked: false,
            isHidden: false
        )
    )

    func setApproveOutcome(_ next: Result<String, AppError>) { approveOutcome = next }
    func setFlagSubmitOutcome(_ next: Result<AbuseReportSubmissionResult, AppError>) { flagSubmitOutcome = next }
    func setModThreadOutcome(_ next: Result<ForumThreadModerationResult, AppError>) { modThreadOutcome = next }

    func submitAbuseReport(
        accessToken: String,
        reporterID: String,
        draft: AbuseReportDraft
    ) async -> Result<AbuseReportSubmissionResult, AppError> { flagSubmitOutcome }

    func fetchOpenVenueRequests(
        accessToken: String,
        limit: Int
    ) async -> Result<[ModerationVenueRequestItem], AppError> {
        .success([
            ModerationVenueRequestItem(
                id: "11111111-1111-4111-8111-111111111111",
                requestType: .updateVenue,
                venueID: "22222222-2222-4222-8222-222222222222",
                venueName: "Round1 Shinjuku",
                venueCity: "Tokyo",
                submitterUsername: "player1",
                reason: "Updated hours",
                status: .pending,
                reviewNote: nil,
                createdAt: "2026-12-01T10:00:00Z"
            )
        ])
    }

    func approveVenueRequest(
        accessToken: String,
        requestID: String,
        reviewNote: String,
        markVerified: Bool,
        forceApply: Bool
    ) async -> Result<String, AppError> { approveOutcome }

    func rejectVenueRequest(
        accessToken: String,
        requestID: String,
        reviewNote: String
    ) async -> Result<Void, AppError> { .success(()) }

    func fetchOpenProblemReports(
        accessToken: String,
        limit: Int
    ) async -> Result<[ModerationProblemReportItem], AppError> { .success([]) }

    func updateProblemReport(
        accessToken: String,
        update: ProblemReportModerationUpdate
    ) async -> Result<Void, AppError> { .success(()) }

    func fetchOpenContentFlags(
        accessToken: String,
        limit: Int
    ) async -> Result<[ModerationContentFlagItem], AppError> { .success([]) }

    func resolveContentFlag(
        accessToken: String,
        flagID: String,
        status: ContentFlagStatus,
        hideTarget: Bool
    ) async -> Result<Void, AppError> { .success(()) }

    func moderateForumThread(
        accessToken: String,
        threadID: String,
        patch: ForumThreadModerationPatch
    ) async -> Result<ForumThreadModerationResult, AppError> { modThreadOutcome }

    func moderateForumPost(
        accessToken: String,
        postID: String,
        isHidden: Bool
    ) async -> Result<ForumPostModerationResult, AppError> {
        .success(ForumPostModerationResult(id: postID, isHidden: isHidden))
    }

    func fetchModerationAuditHistory(
        accessToken: String,
        limit: Int
    ) async -> Result<[ModerationAuditEntry], AppError> {
        .success([
            ModerationAuditEntry(
                id: "rev-1",
                source: .venueRevision,
                actionLabel: "updated",
                summary: "Verified venue",
                actorLabel: "@mod",
                occurredAt: "2026-12-01T12:00:00Z"
            )
        ])
    }
}

@Suite("M6 Moderation Store, Authorization & Safety Lifecycle")
struct M6ModerationStoreTests {
    private let modSession = StoredAuthSession(
        accessToken: "jwt-mod",
        refreshToken: "ref-mod",
        expiresAtEpochSec: 4_000_000_000,
        userID: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
    )
    private let otherSession = StoredAuthSession(
        accessToken: "jwt-other",
        refreshToken: "ref-other",
        expiresAtEpochSec: 4_000_000_000,
        userID: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
    )

    private func makeProfile(role: String, isBanned: Bool = false) -> UserProfile {
        UserProfile(
            id: modSession.userID,
            username: "staff_mod",
            displayName: "Staff Mod",
            role: role,
            isBanned: isBanned,
            createdAt: "2026-11-29T00:00:00Z",
            updatedAt: "2026-12-01T00:00:00Z"
        )
    }

    @Test("Enforces role gate, blocks offline-stale privilege use, and clears queues on revocation or user switch")
    @MainActor
    func authorizationAndRevocationLifecycle() async {
        let profileRemote = FakeM6ProfileRemote(outcome: .success(makeProfile(role: "user")))
        let modRemote = FakeM6ModerationRemote()
        let store = ModerationStore(moderationRemote: modRemote, profileRemote: profileRemote)

        await store.loadQueues(session: modSession)
        #expect(!store.accountSafety.canAccessModeration)
        #expect(store.venueRequests.isEmpty)

        await profileRemote.setOutcome(.success(makeProfile(role: "moderator")))
        await store.loadQueues(session: modSession)
        #expect(store.accountSafety.canAccessModeration)
        #expect(store.venueRequests.count == 1)
        #expect(store.auditEntries.count == 1)

        await profileRemote.setOutcome(.failure(AppError(code: .unavailable, message: "Offline", retryable: true)))
        _ = await store.refreshAuthority(session: modSession)
        #expect(store.accountSafety.isOfflineStale)
        #expect(!store.accountSafety.canAccessModeration)
        #expect(store.venueRequests.isEmpty)

        await profileRemote.setOutcome(.success(makeProfile(role: "moderator")))
        await store.loadQueues(session: modSession)
        await modRemote.setModThreadOutcome(.failure(AppError(code: .forbidden, message: "Revoked")))
        _ = await store.moderateForumThread(
            session: modSession,
            threadID: "33333333-3333-4333-8333-333333333333",
            patch: ForumThreadModerationPatch(isLocked: true)
        )
        #expect(!store.accountSafety.canAccessModeration)
        #expect(store.venueRequests.isEmpty)
        #expect(store.permissionRevokedBanner != nil)

        store.syncSession(otherSession)
        #expect(store.activeUserID == otherSession.userID)
        #expect(store.permissionRevokedBanner == nil)
    }

    @Test("Handles STALE_REVISION Force Apply conflict, neutral abuse report, and mid-session suspension")
    @MainActor
    func staleConflictAndMidSessionSuspension() async {
        let profileRemote = FakeM6ProfileRemote(outcome: .success(makeProfile(role: "moderator")))
        let modRemote = FakeM6ModerationRemote()
        let store = ModerationStore(moderationRemote: modRemote, profileRemote: profileRemote)
        await store.loadQueues(session: modSession)

        await modRemote.setApproveOutcome(
            .failure(
                AppError(
                    code: .conflict,
                    message: "Venue changed since this request was submitted. Review latest state or Force Apply."
                )
            )
        )
        await store.approveVenueRequest(
            session: modSession,
            requestID: "11111111-1111-4111-8111-111111111111"
        )
        if case .staleRevisionConflict = store.actionState {
            #expect(true)
        } else {
            Issue.record("Expected staleRevisionConflict action state")
        }

        store.startAbuseReport(
            AbuseReportDraft(targetType: .thread, targetID: "33333333-3333-4333-8333-333333333333")
        )
        await store.submitAbuseReport(session: modSession)
        if case .submitted(_, let msg) = store.abuseReportState {
            #expect(msg.contains("remains visible"))
        } else {
            Issue.record("Expected neutral submitted confirmation")
        }

        await modRemote.setFlagSubmitOutcome(.failure(AppError(code: .suspended, message: "Suspended")))
        store.startAbuseReport(
            AbuseReportDraft(targetType: .post, targetID: "44444444-4444-4444-8444-444444444444")
        )
        await store.submitAbuseReport(session: modSession)
        #expect(store.accountSafety.isBanned)
        #expect(!store.accountSafety.canWriteCommunity)
        #expect(store.venueRequests.isEmpty)
    }
}
