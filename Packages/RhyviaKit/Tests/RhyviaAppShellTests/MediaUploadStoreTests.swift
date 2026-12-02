import Foundation
import Testing
@testable import RhyviaAppShell
@testable import RhyviaAuth
@testable import RhyviaCore
@testable import RhyviaNetworking

private struct PassthroughImagePreparer: MediaImagePreparing {
    func prepare(
        data: Data,
        purpose: MediaPurpose,
        outputFormat: PreparedImageOutputFormat
    ) -> Result<PreparedMediaImage, AppError> {
        .success(PreparedMediaImage(data: data, mimeType: "image/jpeg", width: 800, height: 600, exifStripped: true))
    }
}

private actor FakeMediaRemote: MediaRemoteDataSource {
    private var scriptedOutcomes: [Result<MediaCompleteUploadResponse, AppError>] = []
    private var delayNanoseconds: UInt64 = 0
    private var capturedRequestIDs: [String] = []
    private var callCount = 0

    func configure(
        outcomes: [Result<MediaCompleteUploadResponse, AppError>],
        delayNanoseconds: UInt64 = 0
    ) {
        scriptedOutcomes = outcomes
        self.delayNanoseconds = delayNanoseconds
    }

    func requestIDs() -> [String] {
        capturedRequestIDs
    }

    func totalCalls() -> Int {
        callCount
    }

    func authorizeUpload(
        accessToken: String,
        request: MediaUploadAuthorizationRequest
    ) async throws -> Result<MediaUploadAuthorizationResponse, AppError> {
        .failure(AppError(code: .unavailable, message: "Unused in fake"))
    }

    func uploadBytes(
        to grant: MediaUploadGrant,
        data: Data,
        contentType: String
    ) async throws -> Result<Void, AppError> {
        .success(())
    }

    func completeUpload(
        accessToken: String,
        mediaID: String,
        request: MediaCompleteUploadRequest
    ) async throws -> Result<MediaCompleteUploadResponse, AppError> {
        .failure(AppError(code: .unavailable, message: "Unused in fake"))
    }

    func resolveMediaURL(
        accessToken: String?,
        mediaID: String,
        variant: MediaImageVariant?
    ) async throws -> Result<MediaResolvedURLResponse, AppError> {
        .failure(AppError(code: .unavailable, message: "Unused in fake"))
    }

    func deleteMedia(accessToken: String, mediaID: String) async throws -> Result<MediaDeleteResponse, AppError> {
        .failure(AppError(code: .unavailable, message: "Unused in fake"))
    }

    func uploadMediaPipeline(
        accessToken: String,
        input: MediaUploadPipelineInput,
        onProgress: (@Sendable (MediaUploadPipelinePhase) async -> Void)?
    ) async throws -> Result<MediaCompleteUploadResponse, AppError> {
        callCount += 1
        capturedRequestIDs.append(input.clientRequestID)
        await onProgress?(.authorizing)
        if delayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: delayNanoseconds)
        }
        try Task.checkCancellation()
        await onProgress?(.uploading(0.5))
        await onProgress?(.finalizing)
        if !scriptedOutcomes.isEmpty {
            return scriptedOutcomes.removeFirst()
        }
        return .success(
            MediaCompleteUploadResponse(
                mediaID: "33333333-3333-4333-8333-333333333333",
                status: .ready,
                visibility: .publicVisibility,
                purpose: input.purpose,
                mimeType: input.mimeType,
                byteSize: input.data.count,
                width: 800,
                height: 600,
                exifStripped: true,
                canonicalURL: "https://media-staging.rhyvia.app/m/vp/src.jpg",
                variants: MediaVariantMap(
                    thumb: "https://media-staging.rhyvia.app/thumb.jpg",
                    card: "https://media-staging.rhyvia.app/card.jpg",
                    detail: "https://media-staging.rhyvia.app/detail.jpg"
                ),
                idempotentReplay: false
            )
        )
    }
}

private final class LockedIDSequence: @unchecked Sendable {
    private let lock = NSLock()
    private let values: [String]
    private var index = 0

    init(values: [String]) {
        self.values = values
    }

    func next() -> String {
        lock.lock()
        defer { lock.unlock() }
        let value = values[min(index, values.count - 1)]
        index += 1
        return value
    }
}

private actor StubProfileAccountRemote: ProfileRemoteDataSource, AccountLifecycleRemoteDataSource {
    var nextDelete: Result<AccountDeletionResult, AppError> = .success(AccountDeletionResult(deleted: true))

    func setNextDelete(_ result: Result<AccountDeletionResult, AppError>) {
        nextDelete = result
    }

    func fetchMyProfile(accessToken: String, userID: String) async -> Result<UserProfile, AppError> {
        .success(UserProfile(id: userID, username: "player"))
    }

    func updateMyProfile(
        accessToken: String,
        userID: String,
        draft: ProfileEditDraft
    ) async -> Result<UserProfile, AppError> {
        .success(UserProfile(id: userID, username: draft.username))
    }

    func deleteAccount(accessToken: String, confirmation: String) async -> Result<AccountDeletionResult, AppError> {
        nextDelete
    }
}

@Suite("M8 MediaUploadStore, Account Reset & Variant Display")
struct MediaUploadStoreTests {
    private let userA = StoredAuthSession(
        userID: "11111111-1111-4111-8111-111111111111",
        accessToken: "jwt-a",
        refreshToken: "ref-a",
        expiresAtEpochSec: 2_000_000
    )
    private let userB = StoredAuthSession(
        userID: "22222222-2222-4222-8222-222222222222",
        accessToken: "jwt-b",
        refreshToken: "ref-b",
        expiresAtEpochSec: 2_000_000
    )

    private func sampleInput(purpose: MediaPurpose = .venuePhoto) -> MediaUploadRequestInput {
        MediaUploadRequestInput(
            rawImageData: Data([0xFF, 0xD8, 0xFF, 0xD9]),
            purpose: purpose,
            entityID: "22222222-2222-4222-8222-222222222222",
            caption: "Cabinet row",
            photoType: "cabinet"
        )
    }

    @Test("Upload succeeds, preserves clientRequestID on transient retry, and rotates on UPLOAD_EXPIRED")
    @MainActor
    func retryIdempotencyAndExpiredRotation() async {
        let remote = FakeMediaRemote()
        let transientError = AppError(code: .unavailable, message: "Network timeout", retryable: true)
        let expiredError = AppError(code: .uploadExpired, message: "Upload authorization expired", retryable: true)
        await remote.configure(outcomes: [.failure(transientError), .failure(expiredError)])

        let ids = [
            "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
            "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
        ]
        let sequence = LockedIDSequence(values: ids)
        let store = MediaUploadStore(
            remote: remote,
            preparer: PassthroughImagePreparer(),
            clock: { 1_000_000 },
            idGenerator: { sequence.next() }
        )

        _ = await store.startUpload(session: userA, input: sampleInput())
        #expect(store.state == .failed(transientError))
        #expect(store.currentClientRequestID == ids[0])

        // Transient failure retry MUST preserve the original clientRequestID.
        _ = await store.retry(session: userA)
        #expect(store.state == .failed(expiredError))
        #expect(store.currentClientRequestID == ids[0])

        // UPLOAD_EXPIRED retry MUST rotate to a fresh clientRequestID and succeed.
        let finalResult = await store.retry(session: userA)
        if case .succeeded(let completed) = store.state {
            #expect(completed.status == .ready)
        } else {
            Issue.record("Expected succeeded state after retry")
        }
        #expect((try? finalResult.get().mediaID) == "33333333-3333-4333-8333-333333333333")
        #expect(store.currentClientRequestID == ids[1])
        #expect(await remote.requestIDs() == [ids[0], ids[0], ids[1]])
    }

    @Test("Duplicate submission is locked while in-flight and cancel() cleanly returns to idle")
    @MainActor
    func duplicateGuardAndCancellation() async {
        let remote = FakeMediaRemote()
        await remote.configure(outcomes: [], delayNanoseconds: 300_000_000)

        let store = MediaUploadStore(
            remote: remote,
            preparer: PassthroughImagePreparer(),
            clock: { 1_000_000 }
        )

        let firstTask = Task {
            await store.startUpload(session: userA, input: sampleInput())
        }
        try? await Task.sleep(nanoseconds: 30_000_000)
        #expect(store.isInFlight)

        let duplicateResult = await store.startUpload(session: userA, input: sampleInput())
        if case .failure(let error) = duplicateResult {
            #expect(error.code == .conflict)
        } else {
            Issue.record("Expected conflict on duplicate concurrent upload")
        }

        store.cancel()
        _ = await firstTask.value
        #expect(store.state == .idle)
        #expect(!store.isInFlight)
        #expect(await remote.totalCalls() == 1)
    }

    @Test("Rejects reportMedia uploads and resets cleanly on account switch or sign-out")
    @MainActor
    func reportMediaBlockedAndAccountSwitchReset() async {
        let remote = FakeMediaRemote()
        let store = MediaUploadStore(
            remote: remote,
            preparer: PassthroughImagePreparer(),
            clock: { 1_000_000 }
        )

        let blocked = await store.startUpload(session: userA, input: sampleInput(purpose: .reportMedia))
        if case .failure(let error) = blocked {
            #expect(error.code == .validationError)
        } else {
            Issue.record("Expected validation error for disabled report_media upload")
        }

        _ = await store.startUpload(session: userA, input: sampleInput(purpose: .avatar))
        #expect(store.lastInput != nil)
        #expect(store.currentClientRequestID != nil)

        store.syncSession(userB)
        #expect(store.state == .idle)
        #expect(store.lastInput == nil)
        #expect(store.currentClientRequestID == nil)
        #expect(store.activeUserID == userB.userID)
    }

    @Test("ProfileAndAccountStore clears MediaImageCache on account switch, sign-out, and confirmed deletion")
    @MainActor
    func profileStoreClearsMediaCacheOnLifecycleEvents() async throws {
        let remote = StubProfileAccountRemote()
        let imageCache = MediaImageCache(maxEntries: 16, maxBytes: 1024)
        let uploadStore = MediaUploadStore(
            remote: FakeMediaRemote(),
            preparer: PassthroughImagePreparer(),
            clock: { 1_000_000 }
        )
        let profileStore = ProfileAndAccountStore(
            profileRemote: remote,
            accountRemote: remote,
            clock: { Date(timeIntervalSince1970: 1_000_000) },
            mediaImageCache: imageCache,
            onAccountMediaReset: { uploadStore.resetForAccountSwitch() }
        )
        let url = try #require(URL(string: "https://media-staging.rhyvia.app/m/vp/card.webp"))

        await profileStore.loadProfile(session: userA)
        _ = await uploadStore.startUpload(session: userA, input: sampleInput())
        #expect(await imageCache.store(Data([1, 2, 3]), forKey: url.absoluteString, url: url))

        await profileStore.syncSession(userB)
        #expect(await imageCache.entryCount == 0)
        #expect(uploadStore.state == .idle)

        #expect(await imageCache.store(Data([4, 5, 6]), forKey: url.absoluteString, url: url))
        await remote.setNextDelete(.failure(AppError(code: .conflict, message: "Sole admin", retryable: false)))
        _ = await profileStore.deleteAccount(session: userB, confirmationText: "DELETE")
        #expect(await imageCache.entryCount == 1)

        await remote.setNextDelete(.success(AccountDeletionResult(deleted: true)))
        _ = await profileStore.deleteAccount(session: userB, confirmationText: "DELETE")
        #expect(await imageCache.entryCount == 0)

        #expect(await imageCache.store(Data([7, 8, 9]), forKey: url.absoluteString, url: url))
        await profileStore.signOut(session: userA)
        #expect(await imageCache.entryCount == 0)
    }

    @Test("Display surfaces select thumb for avatars, card for strips, and detail for previews")
    @MainActor
    func variantSelectionBySurface() {
        #expect(MediaDisplaySurface.avatar.preferredVariant == .thumb)
        #expect(MediaDisplaySurface.venuePhotoStrip.preferredVariant == .card)
        #expect(MediaDisplaySurface.venuePhotoDetail.preferredVariant == .detail)

        let variants = MediaVariantMap(
            thumb: "https://media.rhyvia.app/thumb.webp",
            card: "https://media.rhyvia.app/card.webp",
            detail: "https://media.rhyvia.app/detail.webp"
        )
        let avatarView = MediaAvatarImageView(
            variants: variants,
            fallbackURL: "https://media.rhyvia.app/legacy.jpg",
            displayName: "Fishu"
        )
        #expect(avatarView.resolvedAvatarURL == "https://media.rhyvia.app/thumb.webp")
    }
}
