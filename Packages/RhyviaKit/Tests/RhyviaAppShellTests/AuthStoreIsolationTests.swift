import Foundation
import Testing
@testable import RhyviaAppShell
@testable import RhyviaAuth
@testable import RhyviaCore
@testable import RhyviaNetworking

private actor GatedNotificationRemote: NotificationRemoteDataSource {
    private let item: NotificationItem
    private var gate: CheckedContinuation<Void, Never>?
    private var enteredGate: CheckedContinuation<Void, Never>?
    private var entered = false
    private var released = false

    init(item: NotificationItem) {
        self.item = item
    }

    func waitUntilEntered() async {
        if entered { return }
        await withCheckedContinuation { continuation in enteredGate = continuation }
    }

    func release() {
        released = true
        gate?.resume()
        gate = nil
    }

    func registerPushToken(
        accessToken: String,
        request: PushTokenRegistrationRequest
    ) async -> Result<String, AppError> { .success("id") }

    func unregisterPushToken(
        accessToken: String,
        provider: PushProvider,
        token: String
    ) async -> Result<Void, AppError> { .success(()) }

    func fetchNotifications(
        accessToken: String,
        limit: Int,
        offset: Int,
        unreadOnly: Bool
    ) async -> Result<[NotificationItem], AppError> {
        entered = true
        enteredGate?.resume()
        enteredGate = nil
        if !released {
            await withCheckedContinuation { continuation in gate = continuation }
        }
        return .success([item])
    }

    func markNotificationRead(
        accessToken: String,
        notificationID: String,
        readAtISO: String
    ) async -> Result<Void, AppError> { .success(()) }

    func markAllNotificationsRead(accessToken: String) async -> Result<Int, AppError> { .success(0) }

    func fetchNotificationPreferences(
        accessToken: String,
        userID: String
    ) async -> Result<NotificationPreferences, AppError> { .success(NotificationPreferences(userID: userID)) }

    func upsertNotificationPreferences(
        accessToken: String,
        preferences: NotificationPreferences
    ) async -> Result<NotificationPreferences, AppError> { .success(preferences) }
}

private actor GatedProfileRemote: ProfileRemoteDataSource, AccountLifecycleRemoteDataSource {
    private let profile: UserProfile
    private let shouldGate: Bool
    private var gate: CheckedContinuation<Void, Never>?
    private var enteredGate: CheckedContinuation<Void, Never>?
    private var entered = false
    private var released = false

    init(profile: UserProfile, shouldGate: Bool = false) {
        self.profile = profile
        self.shouldGate = shouldGate
    }

    func waitUntilEntered() async {
        if entered { return }
        await withCheckedContinuation { continuation in enteredGate = continuation }
    }

    func release() {
        released = true
        gate?.resume()
        gate = nil
    }

    func fetchMyProfile(accessToken: String, userID: String) async -> Result<UserProfile, AppError> {
        if shouldGate {
            entered = true
            enteredGate?.resume()
            enteredGate = nil
            if !released {
                await withCheckedContinuation { continuation in gate = continuation }
            }
        }
        return .success(profile)
    }

    func updateMyProfile(
        accessToken: String,
        userID: String,
        draft: ProfileEditDraft
    ) async -> Result<UserProfile, AppError> { .success(profile) }

    func deleteAccount(
        accessToken: String,
        confirmation: String
    ) async -> Result<AccountDeletionResult, AppError> {
        .failure(AppError(code: .unavailable, message: "Unused"))
    }
}

private actor UnauthenticatedModerationRemote: ModerationRemoteDataSource {
    private let unauth = AppError(code: .unauthenticated, message: "Expired")

    func submitAbuseReport(
        accessToken: String,
        reporterID: String,
        draft: AbuseReportDraft
    ) async -> Result<AbuseReportSubmissionResult, AppError> { .failure(unauth) }

    func fetchOpenVenueRequests(
        accessToken: String,
        limit: Int
    ) async -> Result<[ModerationVenueRequestItem], AppError> { .failure(unauth) }

    func approveVenueRequest(
        accessToken: String,
        requestID: String,
        reviewNote: String,
        markVerified: Bool,
        forceApply: Bool
    ) async -> Result<String, AppError> { .failure(unauth) }

    func rejectVenueRequest(
        accessToken: String,
        requestID: String,
        reviewNote: String
    ) async -> Result<Void, AppError> { .failure(unauth) }

    func fetchOpenProblemReports(
        accessToken: String,
        limit: Int
    ) async -> Result<[ModerationProblemReportItem], AppError> { .failure(unauth) }

    func updateProblemReport(
        accessToken: String,
        update: ProblemReportModerationUpdate
    ) async -> Result<Void, AppError> { .failure(unauth) }

    func fetchOpenContentFlags(
        accessToken: String,
        limit: Int
    ) async -> Result<[ModerationContentFlagItem], AppError> { .failure(unauth) }

    func resolveContentFlag(
        accessToken: String,
        flagID: String,
        status: ContentFlagStatus,
        hideTarget: Bool
    ) async -> Result<Void, AppError> { .failure(unauth) }

    func moderateForumThread(
        accessToken: String,
        threadID: String,
        patch: ForumThreadModerationPatch
    ) async -> Result<ForumThreadModerationResult, AppError> { .failure(unauth) }

    func moderateForumPost(
        accessToken: String,
        postID: String,
        isHidden: Bool
    ) async -> Result<ForumPostModerationResult, AppError> { .failure(unauth) }

    func fetchModerationAuditHistory(
        accessToken: String,
        limit: Int
    ) async -> Result<[ModerationAuditEntry], AppError> { .failure(unauth) }
}

@Suite("Account Store Isolation & Late Response Fencing")
struct AuthStoreIsolationTests {
    private let userA = StoredAuthSession(
        userID: "11111111-1111-4111-8111-111111111111",
        accessToken: "jwt-a",
        refreshToken: "ref-a",
        expiresAtEpochSec: 9_000
    )
    private let userB = StoredAuthSession(
        userID: "22222222-2222-4222-8222-222222222222",
        accessToken: "jwt-b",
        refreshToken: "ref-b",
        expiresAtEpochSec: 9_000
    )
    private let expiredUser = StoredAuthSession(
        userID: "11111111-1111-4111-8111-111111111111",
        accessToken: "jwt-expired",
        refreshToken: "ref-expired",
        expiresAtEpochSec: 500
    )

    @Test("Late notification load returning after sign-out cannot repopulate previous user state")
    @MainActor
    func lateNotificationResponseDiscardedAfterSignOut() async {
        let itemA = NotificationItem(
            id: "n-a",
            recipientID: userA.userID,
            type: .forumReply,
            title: "User A notification",
            body: "Private",
            deepLinkPath: "/profile",
            createdAt: "2026-12-01T00:00:00Z"
        )
        let remote = GatedNotificationRemote(item: itemA)
        let store = NotificationsStore(remote: remote, clock: { 1_000 })

        let loadTask = Task { await store.loadInitial(session: userA) }
        await remote.waitUntilEntered()

        store.syncSession(nil)
        #expect(store.activeUserID == nil)
        #expect(store.items.isEmpty)

        await remote.release()
        await loadTask.value

        #expect(store.activeUserID == nil)
        #expect(store.items.isEmpty)
    }

    @Test("Late profile load returning after account switch cannot overwrite new user state")
    @MainActor
    func lateProfileResponseDiscardedAfterAccountSwitch() async {
        let profileA = UserProfile(
            id: userA.userID,
            username: "user_a",
            displayName: "User A",
            role: "user",
            isBanned: false,
            createdAt: "2026-12-01T00:00:00Z",
            updatedAt: "2026-12-01T00:00:00Z"
        )
        let remote = GatedProfileRemote(profile: profileA, shouldGate: true)
        let store = ProfileAndAccountStore(
            profileRemote: remote,
            accountRemote: remote,
            clock: { Date(timeIntervalSince1970: 1_000) }
        )

        let loadTask = Task { await store.loadProfile(session: userA) }
        await remote.waitUntilEntered()

        await store.syncSession(userB)
        await remote.release()
        await loadTask.value

        #expect(store.activeUserID == userB.userID)
        #expect(store.profile == nil)
    }

    @Test("ModerationStore blocks expired sessions and clears queues on unauthenticated failure")
    @MainActor
    func moderationStoreExpiryAndUnauthenticatedDowngrade() async {
        let modProfile = UserProfile(
            id: userA.userID,
            username: "mod_a",
            displayName: "Mod A",
            role: "moderator",
            isBanned: false,
            createdAt: "2026-12-01T00:00:00Z",
            updatedAt: "2026-12-01T00:00:00Z"
        )
        let store = ModerationStore(
            moderationRemote: UnauthenticatedModerationRemote(),
            profileRemote: GatedProfileRemote(profile: modProfile),
            clock: { 1_000 }
        )

        let expiredSafety = await store.refreshAuthority(session: expiredUser)
        #expect(!expiredSafety.canAccessModeration)

        await store.loadQueues(session: userA)
        #expect(!store.accountSafety.canAccessModeration)
        #expect(store.venueRequests.isEmpty)
        #expect(store.queueError?.code == .unauthenticated)
    }
}
