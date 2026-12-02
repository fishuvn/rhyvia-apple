import Foundation
import Testing
@testable import RhyviaAppShell
@testable import RhyviaAuth
@testable import RhyviaCore
@testable import RhyviaNetworking

private actor StubVenueRepoForRouting: VenueRepositoryProtocol {
    private(set) var requestedSlugs: [String] = []

    func loadMapStyles() async -> MobileMetaResponse.MapStylesConfig {
        DefaultVenueRepository.defaultMapStyles
    }

    func loadVenuesInBounds(_ query: VenueBoundsQuery) async throws -> VenueListLoadResult {
        .live(venues: [], totalInBounds: 0, truncated: false, fetchedAt: Date(), cacheMaxAgeSeconds: 30)
    }

    func loadNearbyVenues(_ query: VenueNearbyQuery) async throws -> VenueListLoadResult {
        .live(venues: [], totalInBounds: nil, truncated: false, fetchedAt: Date(), cacheMaxAgeSeconds: 30)
    }

    func loadVenueDetail(slug: String, forceRefresh: Bool) async throws -> VenueDetailLoadResult {
        requestedSlugs.append(slug)
        let venue = PublicVenueDetail(
            id: "11111111-1111-4111-8111-111111111111",
            slug: slug,
            name: "Round1 Shibuya",
            address: "1-2-3 Shibuya",
            city: "Tokyo",
            countryCode: "JP",
            lat: 35.6619,
            lng: 139.6987
        )
        return .live(
            detail: PublicVenueDetailResponse(venue: venue),
            fetchedAt: Date()
        )
    }
}

@MainActor
private final class StubLocationProviderForRouting: OneShotLocationProviding {
    func requestCurrentLocation() async -> LocationFixResult { .permissionDenied }
}

private actor StubForumRemoteForRouting: ForumRemoteDataSource {
    private(set) var openedThreadIDs: [String] = []

    func fetchCategories() async -> Result<[ForumCategory], AppError> { .success([]) }
    func fetchThreads(query: ForumThreadQuery, accessToken: String?) async -> Result<[ForumThreadSummary], AppError> {
        .success([])
    }

    func fetchThreadByID(_ threadID: String, accessToken: String?) async -> Result<ForumThreadSummary, AppError> {
        openedThreadIDs.append(threadID)
        return .success(
            ForumThreadSummary(
                id: threadID,
                categoryID: "general",
                title: "Deep-linked thread",
                body: "Body",
                lastActivityAt: "2026-12-01T00:00:00Z",
                createdAt: "2026-12-01T00:00:00Z",
                author: ForumAuthorSummary(id: "u1", username: "player")
            )
        )
    }

    func fetchThreadPosts(
        threadID: String,
        limit: Int,
        offset: Int,
        accessToken: String?
    ) async -> Result<[ForumPostItem], AppError> { .success([]) }

    func createThread(
        accessToken: String,
        authorID: String,
        draft: ForumThreadDraft
    ) async -> Result<ForumThreadSummary, AppError> {
        .failure(AppError(code: .unavailable, message: "Unused"))
    }

    func createReply(
        accessToken: String,
        authorID: String,
        draft: ForumReplyDraft
    ) async -> Result<ForumPostItem, AppError> {
        .failure(AppError(code: .unavailable, message: "Unused"))
    }
}

private struct PassthroughPickerPreparer: MediaImagePreparing {
    func prepare(
        data: Data,
        purpose: MediaPurpose,
        outputFormat: PreparedImageOutputFormat
    ) -> Result<PreparedMediaImage, AppError> {
        .success(PreparedMediaImage(data: data, mimeType: "image/jpeg", width: 640, height: 640, exifStripped: true))
    }
}

private actor StubPickerMediaRemote: MediaRemoteDataSource {
    var outcomes: [Result<MediaCompleteUploadResponse, AppError>] = []
    private(set) var receivedPurposes: [MediaPurpose] = []

    func setOutcomes(_ next: [Result<MediaCompleteUploadResponse, AppError>]) {
        outcomes = next
    }

    func authorizeUpload(
        accessToken: String,
        request: MediaUploadAuthorizationRequest
    ) async throws -> Result<MediaUploadAuthorizationResponse, AppError> {
        .failure(AppError(code: .unavailable, message: "Unused"))
    }

    func uploadBytes(
        to grant: MediaUploadGrant,
        data: Data,
        contentType: String
    ) async throws -> Result<Void, AppError> { .success(()) }

    func completeUpload(
        accessToken: String,
        mediaID: String,
        request: MediaCompleteUploadRequest
    ) async throws -> Result<MediaCompleteUploadResponse, AppError> {
        .failure(AppError(code: .unavailable, message: "Unused"))
    }

    func resolveMediaURL(
        accessToken: String?,
        mediaID: String,
        variant: MediaImageVariant?
    ) async throws -> Result<MediaResolvedURLResponse, AppError> {
        .failure(AppError(code: .unavailable, message: "Unused"))
    }

    func deleteMedia(accessToken: String, mediaID: String) async throws -> Result<MediaDeleteResponse, AppError> {
        .failure(AppError(code: .unavailable, message: "Unused"))
    }

    func uploadMediaPipeline(
        accessToken: String,
        input: MediaUploadPipelineInput,
        onProgress: (@Sendable (MediaUploadPipelinePhase) async -> Void)?
    ) async throws -> Result<MediaCompleteUploadResponse, AppError> {
        receivedPurposes.append(input.purpose)
        await onProgress?(.authorizing)
        await onProgress?(.uploading(0.5))
        await onProgress?(.finalizing)
        if !outcomes.isEmpty {
            return outcomes.removeFirst()
        }
        return .success(
            MediaCompleteUploadResponse(
                mediaID: "33333333-3333-4333-8333-333333333333",
                status: .ready,
                visibility: .publicVisibility,
                purpose: input.purpose,
                mimeType: input.mimeType,
                byteSize: input.data.count,
                width: 640,
                height: 640,
                exifStripped: true,
                canonicalURL: "https://media.rhyvia.app/m/photo.jpg"
            )
        )
    }
}

private actor SimpleTokenStore: AuthTokenStore {
    var stored: StoredAuthSession?
    func readSession() async -> StoredAuthSession? { stored }
    func writeSession(_ session: StoredAuthSession) async throws { stored = session }
    func savePendingPKCE(state: String, codeVerifier: String) async throws {}
    func consumePendingPKCE(state: String) async -> String? { nil }
    func clearAll() async { stored = nil }
}

private struct NoOpRefresher: AuthTokenRefresher {
    func refresh(refreshToken: String) async throws -> StoredAuthSession? { nil }
}

private actor NoOpCacheWiper: AccountCacheWiper {
    func wipeAccountScopedCaches() async {}
}

@Suite("Gate E1 Root Navigation, Session Propagation & Photo Picker Lifecycle")
struct GateE1RuntimeWiringTests {
    private let validSession = StoredAuthSession(
        userID: "11111111-1111-4111-8111-111111111111",
        accessToken: "jwt-active",
        refreshToken: "rt-active",
        expiresAtEpochSec: 2_000_000_000
    )

    @Test("RootNavigationState routes venue, songs, forum, and profile tab deep links cleanly")
    @MainActor
    func rootDeepLinkNavigation() async {
        let nav = RootNavigationState()
        let venueRepo = StubVenueRepoForRouting()
        let venueStore = VenueDiscoveryStore(
            repository: venueRepo,
            locationProvider: StubLocationProviderForRouting()
        )
        let forumRemote = StubForumRemoteForRouting()
        let forumStore = ForumStore(remote: forumRemote)

        nav.applyDeepLink(
            .venueDetail(slug: "round1-shibuya"),
            venueStore: venueStore,
            forumStore: forumStore,
            session: validSession
        )
        await venueStore.awaitActiveDetailForTesting()
        #expect(nav.selectedDestination == .map)
        #expect(venueStore.detailPresentation?.slug == "round1-shibuya")
        #expect(await venueRepo.requestedSlugs == ["round1-shibuya"])

        nav.applyDeepLink(.songs, venueStore: venueStore, forumStore: forumStore, session: validSession)
        #expect(nav.selectedDestination == .songs)

        let threadID = "22222222-2222-4222-8222-222222222222"
        nav.applyDeepLink(
            .forumThread(threadID: threadID, postID: nil),
            venueStore: venueStore,
            forumStore: forumStore,
            session: validSession
        )
        try? await Task.sleep(nanoseconds: 50_000_000)
        #expect(nav.selectedDestination == .community)
        #expect(forumStore.activeDetail?.threadID == threadID)

        nav.applyDeepLink(
            .profile(tab: "contributions"),
            venueStore: venueStore,
            forumStore: forumStore,
            session: validSession
        )
        #expect(nav.selectedDestination == .profile)
        #expect(nav.requestedProfileSection == .contributions)
    }

    @Test("AuthSessionCoordinator propagates session changes and clears on sign-out")
    @MainActor
    func authSessionPropagation() async throws {
        let tokenStore = SimpleTokenStore()
        let coordinator = AuthSessionCoordinator(
            tokenStore: tokenStore,
            refresher: NoOpRefresher(),
            cacheWiper: NoOpCacheWiper()
        )
        await coordinator.restoreSession()
        #expect(coordinator.currentSession == nil)

        try await coordinator.onSessionEstablished(validSession)
        #expect(coordinator.currentSession == validSession)

        await coordinator.signOutLocally()
        #expect(coordinator.currentSession == nil)
    }

    @Test("MediaUploadStore.handlePickedImage handles selection, error, retry, and cancellation")
    @MainActor
    func photoPickerUploadLifecycle() async {
        let remote = StubPickerMediaRemote()
        let store = MediaUploadStore(
            remote: remote,
            preparer: PassthroughPickerPreparer(),
            clock: { 1_000_000 }
        )
        let context = MediaPhotoPickerContext(
            purpose: .venuePhoto,
            entityID: "44444444-4444-4444-8444-444444444444",
            caption: "Main cabinet row",
            photoType: "cabinet"
        )

        // Read error from picker transitions cleanly to failed state
        let readFailure = await store.handlePickedImage(
            .failed("Image unreadable"),
            context: context,
            session: validSession
        )
        if case .failure(let err) = readFailure {
            #expect(err.code == .validationError)
        } else {
            Issue.record("Expected validation failure on picker read error")
        }

        // Picker cancel returns to idle
        let cancelled = await store.handlePickedImage(.cancelled, context: context, session: validSession)
        #expect(cancelled == nil)
        #expect(store.state == .idle)

        // Transient upload failure followed by retry succeeds
        await remote.setOutcomes([.failure(AppError(code: .unavailable, message: "Offline", retryable: true))])
        let imageBytes = Data([0xFF, 0xD8, 0xFF, 0xD9])
        _ = await store.handlePickedImage(.loaded(imageBytes), context: context, session: validSession)
        if case .failed(let err) = store.state {
            #expect(err.code == .unavailable)
        } else {
            Issue.record("Expected failed state after transient network failure")
        }

        let retryOutcome = await store.retry(session: validSession)
        if case .success(let completed) = retryOutcome {
            #expect(completed.status == .ready)
        } else {
            Issue.record("Expected retry to succeed")
        }
        #expect(await remote.receivedPurposes == [.venuePhoto, .venuePhoto])
    }
}
