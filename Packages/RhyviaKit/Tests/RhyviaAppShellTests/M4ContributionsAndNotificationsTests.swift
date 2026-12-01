import Foundation
import Testing
import RhyviaAppShell
import RhyviaAuth
import RhyviaCore
import RhyviaNetworking

private actor FakeContributionRemote: ContributionRemoteDataSource {
    var nextConfirmResult: Result<CabinetConfirmationResult, AppError> = .success(
        CabinetConfirmationResult(
            cabinetID: "44444444-4444-4444-8444-444444444444",
            confirmedAt: "2026-12-01T15:00:00Z"
        )
    )
    var capturedReportKeys: [String] = []
    var nextReportResult: Result<ProblemReportRecord, AppError>?
    var capturedChangeKeys: [String] = []

    func setConfirmResult(_ result: Result<CabinetConfirmationResult, AppError>) {
        nextConfirmResult = result
    }

    func setReportResult(_ result: Result<ProblemReportRecord, AppError>?) {
        nextReportResult = result
    }

    func confirmCabinetWorking(
        accessToken: String,
        cabinetID: String
    ) async -> Result<CabinetConfirmationResult, AppError> {
        nextConfirmResult
    }

    func submitProblemReport(
        accessToken: String,
        reporterID: String,
        draft: ProblemReportDraft
    ) async -> Result<ProblemReportRecord, AppError> {
        capturedReportKeys.append(draft.clientRequestID)
        if let nextReportResult { return nextReportResult }
        return .success(
            ProblemReportRecord(
                id: "55555555-5555-4555-8555-555555555555",
                venueID: draft.venueID,
                category: draft.category,
                severity: draft.severity,
                title: draft.title,
                description: draft.description,
                createdAt: "2026-12-01T15:00:00Z"
            )
        )
    }

    func fetchMyProblemReports(
        accessToken: String,
        reporterID: String,
        limit: Int
    ) async -> Result<[ProblemReportRecord], AppError> { .success([]) }

    func submitVenueChangeRequest(
        accessToken: String,
        submittedBy: String,
        draft: VenueChangeRequestDraft
    ) async -> Result<VenueChangeRequestRecord, AppError> {
        capturedChangeKeys.append(draft.clientRequestID)
        return .success(
            VenueChangeRequestRecord(
                id: "66666666-6666-4666-8666-666666666666",
                requestType: draft.requestType,
                venueID: draft.venueID,
                reason: draft.reason,
                createdAt: "2026-12-01T15:00:00Z"
            )
        )
    }

    func fetchMyVenueChangeRequests(
        accessToken: String,
        submittedBy: String,
        limit: Int
    ) async -> Result<[VenueChangeRequestRecord], AppError> { .success([]) }
}

private actor FakeInboxRemote: NotificationRemoteDataSource {
    var pages: [Int: [NotificationItem]] = [:]
    var fetchShouldFail = false
    var prefsShouldFail = false

    func setPages(_ next: [Int: [NotificationItem]]) { pages = next }
    func setFetchShouldFail(_ fail: Bool) { fetchShouldFail = fail }
    func setPrefsShouldFail(_ fail: Bool) { prefsShouldFail = fail }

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
        if fetchShouldFail {
            return .failure(AppError(code: .unavailable, message: "Offline", retryable: true))
        }
        let items = pages[offset] ?? []
        return .success(unreadOnly ? items.filter(\.isUnread) : items)
    }

    func markNotificationRead(
        accessToken: String,
        notificationID: String,
        readAtISO: String
    ) async -> Result<Void, AppError> { .success(()) }

    func markAllNotificationsRead(accessToken: String) async -> Result<Int, AppError> { .success(2) }

    func fetchNotificationPreferences(
        accessToken: String,
        userID: String
    ) async -> Result<NotificationPreferences, AppError> { .success(NotificationPreferences(userID: userID)) }

    func upsertNotificationPreferences(
        accessToken: String,
        preferences: NotificationPreferences
    ) async -> Result<NotificationPreferences, AppError> {
        if prefsShouldFail {
            return .failure(AppError(code: .unavailable, message: "Save failed", retryable: true))
        }
        return .success(preferences)
    }
}

@Suite("M4 Contributions & Notifications Stores")
struct M4ContributionsAndNotificationsTests {
    private let userA = StoredAuthSession(
        userId: "11111111-1111-4111-8111-111111111111",
        accessToken: "jwt-a",
        refreshToken: "ref-a",
        expiresAtEpochSec: 2_000_000_000
    )
    private let userB = StoredAuthSession(
        userId: "22222222-2222-4222-8222-222222222222",
        accessToken: "jwt-b",
        refreshToken: "ref-b",
        expiresAtEpochSec: 2_000_000_000
    )
    private let venueID = "33333333-3333-4333-8333-333333333333"
    private let cabinetID = "44444444-4444-4444-8444-444444444444"

    @Test("Contributions store handles confirmation errors, idempotent retry, and user switch reset")
    @MainActor
    func contributionsFlow() async {
        let remote = FakeContributionRemote()
        let store = VenueContributionsStore(remote: remote, clock: { 1_000_000 })

        // Guest blocked
        let guestRes = await store.confirmCabinetWorking(session: nil, cabinetID: cabinetID)
        if case .failure(let err) = guestRes {
            #expect(err.code == .unauthenticated)
        } else {
            Issue.record("Expected unauthenticated error")
        }

        // Suspended + cooldown + success
        await remote.setConfirmResult(.failure(AppError(code: .suspended, message: "Suspended")))
        _ = await store.confirmCabinetWorking(session: userA, cabinetID: cabinetID)
        #expect(store.cabinetConfirmStates[cabinetID] == .failed(AppError(code: .suspended, message: "Suspended")))

        await remote.setConfirmResult(
            .success(CabinetConfirmationResult(cabinetID: cabinetID, confirmedAt: "2026-12-01T15:00:00Z"))
        )
        _ = await store.confirmCabinetWorking(session: userA, cabinetID: cabinetID)
        #expect(store.cabinetConfirmStates[cabinetID] == .confirmed(confirmedAt: "2026-12-01T15:00:00Z"))

        // Problem report retry preserves clientRequestID and handles 23505 conflict idempotently
        store.startProblemReportDraft(venueID: venueID, cabinetID: cabinetID)
        store.problemReportDraft?.title = "Dead sensor"
        store.problemReportDraft?.description = "Sensor unresponsive on player 1."
        let originalKey = store.problemReportDraft?.clientRequestID

        await remote.setReportResult(.failure(AppError(code: .unavailable, message: "Offline", retryable: true)))
        _ = await store.submitProblemReport(session: userA)
        await remote.setReportResult(.failure(AppError(code: .conflict, message: "Already received")))
        _ = await store.submitProblemReport(session: userA)

        #expect(store.problemReportState == .succeeded(record: nil, idempotentDuplicate: true))
        let keys = await remote.capturedReportKeys
        #expect(keys == [originalKey ?? "", originalKey ?? ""])

        // Venue change request + user switch wipe
        store.startVenueChangeDraft(
            VenueChangeRequestDraft(
                requestType: .updateVenue,
                venueID: venueID,
                reason: "Updated hours",
                payload: VenueChangePayload(hoursText: "10:00-22:00")
            )
        )
        _ = await store.submitVenueChangeRequest(session: userA)
        #expect(store.myVenueChangeRequests.count == 1)

        store.syncSession(userB)
        #expect(store.myVenueChangeRequests.isEmpty)
        #expect(store.cabinetConfirmStates.isEmpty)
    }

    private func makeSampleInboxItems() -> [NotificationItem] {
        [
            NotificationItem(
                id: "n1",
                recipientID: userA.userId,
                type: .forumReply,
                title: "New reply",
                body: "Someone replied.",
                deepLinkPath: "/forum/11111111-1111-4111-8111-111111111111",
                createdAt: "2026-12-01T15:00:00Z"
            ),
            NotificationItem(
                id: "n2",
                recipientID: userA.userId,
                type: .venueRequestApproved,
                title: "Approved",
                body: "Approved.",
                deepLinkPath: "/venues/dream-games-long-bi-n",
                createdAt: "2026-12-01T14:00:00Z"
            ),
            NotificationItem(
                id: "n3",
                recipientID: userA.userId,
                type: .accountSecurity,
                title: "Security",
                body: "Status changed.",
                deepLinkPath: "/profile?tab=security",
                createdAt: "2026-12-01T13:00:00Z"
            )
        ]
    }

    @Test("Notifications store handles pagination, mark read, and mark all read")
    @MainActor
    func notificationsInboxPaginationAndReadState() async {
        let remote = FakeInboxRemote()
        let sample = makeSampleInboxItems()
        await remote.setPages([0: Array(sample.prefix(2)), 2: [sample[2]]])

        let store = NotificationsStore(
            remote: remote,
            pageSize: 2,
            nowISO: { "2026-12-01T16:00:00Z" },
            clock: { 1_000_000 }
        )

        await store.loadInitial(session: userA)
        #expect(store.items.count == 2)
        #expect(store.unreadCount == 2)
        #expect(store.hasMore == true)

        await store.loadNextPage(session: userA)
        #expect(store.items.count == 3)
        #expect(store.hasMore == false)

        _ = await store.markItemRead(session: userA, notificationID: "n1")
        #expect(store.unreadCount == 2)

        _ = await store.markAllRead(session: userA)
        #expect(store.unreadCount == 0)
    }

    @Test("Notifications store handles stale offline cache, prefs rollback, and user switch")
    @MainActor
    func notificationsOfflineAndPreferencesRollback() async {
        let remote = FakeInboxRemote()
        let sample = makeSampleInboxItems()
        await remote.setPages([0: sample])

        let store = NotificationsStore(
            remote: remote,
            pageSize: 10,
            nowISO: { "2026-12-01T16:00:00Z" },
            clock: { 1_000_000 }
        )

        await store.loadInitial(session: userA)
        await remote.setFetchShouldFail(true)
        await store.loadInitial(session: userA)
        #expect(store.items.count == 3)
        #expect(store.staleBanner != nil)

        await store.loadPreferences(session: userA)
        #expect(store.preferences?.forumReplies == true)
        await remote.setPrefsShouldFail(true)
        _ = await store.updatePreferences(session: userA) { $0.forumReplies = false }
        #expect(store.preferences?.forumReplies == true)
        #expect(store.preferencesError != nil)

        store.syncSession(userB)
        #expect(store.items.isEmpty)
        #expect(store.preferences == nil)
    }
}
