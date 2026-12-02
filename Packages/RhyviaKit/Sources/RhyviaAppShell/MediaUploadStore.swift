import Foundation
import Observation
import RhyviaAuth
import RhyviaCore
import RhyviaNetworking

public enum MediaUploadState: Equatable, Sendable {
    case idle
    case preparing
    case authorizing
    case uploading(Double)
    case finalizing
    case succeeded(MediaCompleteUploadResponse)
    case failed(AppError)
}

public struct MediaUploadRequestInput: Equatable, Sendable {
    public let rawImageData: Data
    public let purpose: MediaPurpose
    public let entityID: String?
    public let caption: String?
    public let photoType: String?
    public let cabinetID: String?

    public init(
        rawImageData: Data,
        purpose: MediaPurpose,
        entityID: String? = nil,
        caption: String? = nil,
        photoType: String? = nil,
        cabinetID: String? = nil
    ) {
        self.rawImageData = rawImageData
        self.purpose = purpose
        self.entityID = entityID
        self.caption = caption
        self.photoType = photoType
        self.cabinetID = cabinetID
    }
}

/// Main-actor upload state machine for venue photos and profile avatars.
/// Enforces duplicate-submission locking, cooperative cancellation, idempotent `clientRequestID`
/// preservation across retries (with automatic rotation after `UPLOAD_EXPIRED`), and full state
/// reset on account switch or sign-out. Problem-report attachments are intentionally excluded.
@MainActor
@Observable
public final class MediaUploadStore {
    public internal(set) var state: MediaUploadState = .idle
    public private(set) var activeUserID: String?
    public private(set) var currentClientRequestID: String?
    public private(set) var lastInput: MediaUploadRequestInput?

    private let remote: any MediaRemoteDataSource
    private let preparer: any MediaImagePreparing
    private let clock: @Sendable () -> TimeInterval
    private let idGenerator: @Sendable () -> String
    private var activeTask: Task<Result<MediaCompleteUploadResponse, AppError>, Never>?
    private var uploadGeneration: UInt64 = 0

    public init(
        remote: any MediaRemoteDataSource,
        preparer: any MediaImagePreparing = NativeImagePreparer(),
        clock: @escaping @Sendable () -> TimeInterval = { Date().timeIntervalSince1970 },
        idGenerator: @escaping @Sendable () -> String = { UUIDValidator.newID() }
    ) {
        self.remote = remote
        self.preparer = preparer
        self.clock = clock
        self.idGenerator = idGenerator
    }

    public var isInFlight: Bool {
        if activeTask != nil { return true }
        switch state {
        case .preparing, .authorizing, .uploading, .finalizing:
            return true
        case .idle, .succeeded, .failed:
            return false
        }
    }

    public func syncSession(_ session: StoredAuthSession?) {
        let validUID = validSession(session)?.userID
        if let previousUID = activeUserID, validUID != previousUID {
            resetForAccountSwitch(activeUserID: validUID)
        } else if activeUserID == nil, let validUID {
            activeUserID = validUID
        }
    }

    public func resetForAccountSwitch(activeUserID: String? = nil) {
        uploadGeneration &+= 1
        activeTask?.cancel()
        activeTask = nil
        self.activeUserID = activeUserID
        lastInput = nil
        currentClientRequestID = nil
        state = .idle
    }

    public func cancel() {
        uploadGeneration &+= 1
        activeTask?.cancel()
        activeTask = nil
        state = .idle
    }

    @discardableResult
    public func startUpload(
        session: StoredAuthSession?,
        input: MediaUploadRequestInput
    ) async -> Result<MediaCompleteUploadResponse, AppError> {
        syncSession(session)
        if isInFlight {
            return .failure(AppError(code: .conflict, message: "An upload is already in progress.", retryable: false))
        }
        guard let valid = validSession(session) else {
            let error = AppError(code: .unauthenticated, message: "Sign in to upload media.", retryable: false)
            state = .failed(error)
            return .failure(error)
        }
        if input.purpose == .reportMedia {
            let error = AppError(
                code: .validationError,
                message: "Problem-report attachment uploads are not enabled in this build.",
                retryable: false
            )
            state = .failed(error)
            return .failure(error)
        }
        let requestID = idGenerator()
        lastInput = input
        currentClientRequestID = requestID
        return await executeUpload(session: valid, input: input, clientRequestID: requestID)
    }

    @discardableResult
    public func retry(
        session: StoredAuthSession?
    ) async -> Result<MediaCompleteUploadResponse, AppError> {
        syncSession(session)
        if isInFlight {
            return .failure(AppError(code: .conflict, message: "An upload is already in progress.", retryable: false))
        }
        guard let input = lastInput else {
            let error = AppError(code: .validationError, message: "No previous upload available to retry.")
            state = .failed(error)
            return .failure(error)
        }
        guard let valid = validSession(session) else {
            let error = AppError(code: .unauthenticated, message: "Sign in to retry upload.", retryable: false)
            state = .failed(error)
            return .failure(error)
        }

        let shouldRotateID: Bool
        if case .failed(let lastError) = state, lastError.code == .uploadExpired {
            shouldRotateID = true
        } else {
            shouldRotateID = currentClientRequestID == nil
        }

        let requestID = shouldRotateID ? idGenerator() : (currentClientRequestID ?? idGenerator())
        currentClientRequestID = requestID
        return await executeUpload(session: valid, input: input, clientRequestID: requestID)
    }

    private func executeUpload(
        session: StoredAuthSession,
        input: MediaUploadRequestInput,
        clientRequestID: String
    ) async -> Result<MediaCompleteUploadResponse, AppError> {
        uploadGeneration &+= 1
        let generation = uploadGeneration

        let task = Task<Result<MediaCompleteUploadResponse, AppError>, Never> {
            await self.runUploadTask(
                generation: generation,
                accessToken: session.accessToken,
                input: input,
                clientRequestID: clientRequestID
            )
        }
        activeTask = task
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func runUploadTask(
        generation: UInt64,
        accessToken: String,
        input: MediaUploadRequestInput,
        clientRequestID: String
    ) async -> Result<MediaCompleteUploadResponse, AppError> {
        defer {
            if uploadGeneration == generation {
                activeTask = nil
            }
        }
        if uploadGeneration == generation {
            state = .preparing
        }
        if Task.isCancelled {
            return handleCancellation(generation: generation)
        }
        let prepared: PreparedMediaImage
        switch preparer.prepare(data: input.rawImageData, purpose: input.purpose) {
        case .success(let image):
            prepared = image
        case .failure(let error):
            if uploadGeneration == generation {
                state = .failed(error)
            }
            return .failure(error)
        }
        if Task.isCancelled {
            return handleCancellation(generation: generation)
        }
        let pipelineInput = MediaUploadPipelineInput(
            data: prepared.data,
            mimeType: prepared.mimeType,
            purpose: input.purpose,
            entityID: input.entityID,
            clientRequestID: clientRequestID,
            caption: input.caption,
            photoType: input.photoType,
            cabinetID: input.cabinetID
        )
        return await invokePipeline(
            generation: generation,
            accessToken: accessToken,
            pipelineInput: pipelineInput
        )
    }

    private func invokePipeline(
        generation: UInt64,
        accessToken: String,
        pipelineInput: MediaUploadPipelineInput
    ) async -> Result<MediaCompleteUploadResponse, AppError> {
        do {
            let outcome = try await remote.uploadMediaPipeline(
                accessToken: accessToken,
                input: pipelineInput,
                onProgress: { [weak self] phase in
                    await MainActor.run {
                        self?.applyPhase(phase, generation: generation)
                    }
                }
            )
            if Task.isCancelled {
                return handleCancellation(generation: generation)
            }
            if uploadGeneration == generation {
                switch outcome {
                case .success(let response):
                    state = .succeeded(response)
                case .failure(let error):
                    state = .failed(error)
                }
            }
            return outcome
        } catch is CancellationError {
            return handleCancellation(generation: generation)
        } catch {
            let mapped = AppError(code: .unavailable, message: error.localizedDescription, retryable: true)
            if uploadGeneration == generation {
                state = .failed(mapped)
            }
            return .failure(mapped)
        }
    }

    private func applyPhase(_ phase: MediaUploadPipelinePhase, generation: UInt64) {
        guard uploadGeneration == generation else { return }
        switch phase {
        case .authorizing:
            state = .authorizing
        case .uploading(let fraction):
            state = .uploading(min(max(fraction, 0.0), 1.0))
        case .finalizing:
            state = .finalizing
        }
    }

    private func handleCancellation(generation: UInt64) -> Result<MediaCompleteUploadResponse, AppError> {
        if uploadGeneration == generation {
            state = .idle
        }
        return .failure(AppError(code: .unavailable, message: "Upload cancelled.", retryable: true))
    }

    private func validSession(_ session: StoredAuthSession?) -> StoredAuthSession? {
        guard let session, !session.isExpired(nowEpochSec: clock()) else { return nil }
        return session
    }
}
