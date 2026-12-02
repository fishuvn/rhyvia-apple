import Foundation
import SwiftUI
import RhyviaAuth
import RhyviaCore
import RhyviaDesignSystem
#if canImport(PhotosUI)
import PhotosUI
#endif

public enum MediaPickerSelectionResult: Equatable, Sendable {
    case loaded(Data)
    case cancelled
    case failed(String)
}

public struct MediaPhotoPickerContext: Equatable, Sendable {
    public let purpose: MediaPurpose
    public let entityID: String?
    public let caption: String?
    public let photoType: String?
    public let cabinetID: String?

    public init(
        purpose: MediaPurpose,
        entityID: String? = nil,
        caption: String? = nil,
        photoType: String? = nil,
        cabinetID: String? = nil
    ) {
        self.purpose = purpose
        self.entityID = entityID
        self.caption = caption
        self.photoType = photoType
        self.cabinetID = cabinetID
    }
}

public extension MediaUploadStore {
    /// Deterministic entry point connecting SwiftUI `PhotosPicker` results to `MediaUploadStore`.
    @discardableResult
    func handlePickedImage(
        _ selection: MediaPickerSelectionResult,
        context: MediaPhotoPickerContext,
        session: StoredAuthSession?
    ) async -> Result<MediaCompleteUploadResponse, AppError>? {
        switch selection {
        case .cancelled:
            cancel()
            return nil
        case .failed(let message):
            let error = AppError(code: .validationError, message: message, retryable: false)
            state = .failed(error)
            return .failure(error)
        case .loaded(let data):
            let input = MediaUploadRequestInput(
                rawImageData: data,
                purpose: context.purpose,
                entityID: context.entityID,
                caption: context.caption,
                photoType: context.photoType,
                cabinetID: context.cabinetID
            )
            return await startUpload(session: session, input: input)
        }
    }
}

/// Reusable SwiftUI `PhotosPicker` (images-only) control wired to `MediaUploadStore`.
/// Supports venue photos and profile avatars only (`report_media` and videos are excluded).
public struct MediaPhotoUploadControl: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Bindable private var store: MediaUploadStore
    #if canImport(PhotosUI)
    @State private var selectedPhotoItem: PhotosPickerItem?
    #endif
    @State private var isLoadingSelection = false
    @State private var loadTask: Task<Void, Never>?
    @State private var captionDraft = ""

    private let purpose: MediaPurpose
    private let entityID: String?
    private let defaultPhotoType: String?
    private let isDisabled: Bool
    private let currentSession: () -> StoredAuthSession?
    private let onUploadCompleted: ((MediaCompleteUploadResponse) -> Void)?

    public init(
        store: MediaUploadStore,
        purpose: MediaPurpose,
        entityID: String? = nil,
        defaultPhotoType: String? = nil,
        isDisabled: Bool = false,
        currentSession: @escaping () -> StoredAuthSession?,
        onUploadCompleted: ((MediaCompleteUploadResponse) -> Void)? = nil
    ) {
        self.store = store
        self.purpose = purpose
        self.entityID = entityID
        self.defaultPhotoType = defaultPhotoType
        self.isDisabled = isDisabled
        self.currentSession = currentSession
        self.onUploadCompleted = onUploadCompleted
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if currentSession() == nil {
                Text(signedOutHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                if purpose == .venuePhoto {
                    TextField("Optional photo caption", text: $captionDraft)
                        .textFieldStyle(.roundedBorder)
                        .disabled(isBusy || isDisabled)
                }
                pickerAndActionsRow
                statusContent
            }
        }
        .onDisappear {
            loadTask?.cancel()
            loadTask = nil
        }
        #if canImport(PhotosUI)
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let item = newItem else { return }
            selectedPhotoItem = nil
            startLoadingSelection(item)
        }
        #endif
    }

    private var isBusy: Bool {
        isLoadingSelection || store.isInFlight
    }

    private var signedOutHint: String {
        purpose == .avatar
            ? "Sign in to upload a profile avatar."
            : "Sign in to upload venue photos."
    }

    private var pickerButtonTitle: String {
        purpose == .avatar ? "Choose Avatar Photo" : "Add Venue Photo"
    }

    @ViewBuilder
    private var pickerAndActionsRow: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                photoPickerButton
                if isBusy {
                    cancelButton
                }
            }
        } else {
            HStack(spacing: 10) {
                photoPickerButton
                if isBusy {
                    cancelButton
                }
            }
        }
    }

    @ViewBuilder
    private var photoPickerButton: some View {
        #if canImport(PhotosUI)
        let title = pickerButtonTitle
        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
            Label(title, systemImage: "photo.badge.plus")
                .frame(minHeight: 44)
        }
        .buttonStyle(.bordered)
        .disabled(isBusy || isDisabled || purpose == .reportMedia)
        .accessibilityLabel(title)
        #else
        Text("Photo library selection is unavailable on this platform.")
            .font(.caption)
            .foregroundStyle(.secondary)
        #endif
    }

    private var cancelButton: some View {
        Button("Cancel", role: .cancel) {
            cancelSelectionAndUpload()
        }
        .buttonStyle(.bordered)
        .frame(minHeight: 44)
    }

    @ViewBuilder
    private var statusContent: some View {
        if isLoadingSelection {
            HStack(spacing: 8) {
                ProgressView()
                Text("Reading selected photo...")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            uploadStateContent
        }
    }

    @ViewBuilder
    private var uploadStateContent: some View {
        switch store.state {
        case .idle:
            EmptyView()
        case .preparing:
            progressRow("Preparing photo & removing EXIF metadata...")
        case .authorizing:
            progressRow("Authorizing upload...")
        case .uploading(let fraction):
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: fraction, total: 1.0)
                Text("Uploading photo (\(Int(fraction * 100))%)...")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        case .finalizing:
            progressRow("Finalizing upload...")
        case .succeeded:
            StatusPill(
                label: purpose == .avatar ? "Avatar updated" : "Venue photo uploaded",
                tone: .healthy
            )
        case .failed(let error):
            VStack(alignment: .leading, spacing: 6) {
                StatusPill(label: error.message, tone: .critical)
                if store.lastInput != nil {
                    Button("Retry Upload") {
                        retryUpload()
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .disabled(isBusy || isDisabled)
                }
            }
        }
    }

    private func progressRow(_ title: String) -> some View {
        HStack(spacing: 8) {
            ProgressView()
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private extension MediaPhotoUploadControl {
    func cancelSelectionAndUpload() {
        loadTask?.cancel()
        loadTask = nil
        isLoadingSelection = false
        store.cancel()
    }

    func retryUpload() {
        Task {
            let outcome = await store.retry(session: currentSession())
            if case .success(let response) = outcome {
                captionDraft = ""
                onUploadCompleted?(response)
            }
        }
    }

    #if canImport(PhotosUI)
    func startLoadingSelection(_ item: PhotosPickerItem) {
        loadTask?.cancel()
        isLoadingSelection = true
        let trimmedCaption = captionDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let context = MediaPhotoPickerContext(
            purpose: purpose,
            entityID: entityID,
            caption: trimmedCaption.isEmpty ? nil : trimmedCaption,
            photoType: defaultPhotoType
        )
        loadTask = Task {
            await executePickedItemLoad(item: item, context: context)
        }
    }

    func executePickedItemLoad(
        item: PhotosPickerItem,
        context: MediaPhotoPickerContext
    ) async {
        defer {
            isLoadingSelection = false
            loadTask = nil
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                guard !Task.isCancelled else { return }
                _ = await store.handlePickedImage(
                    .failed("Could not read selected image data."),
                    context: context,
                    session: currentSession()
                )
                return
            }
            guard !Task.isCancelled else {
                _ = await store.handlePickedImage(.cancelled, context: context, session: currentSession())
                return
            }
            isLoadingSelection = false
            let outcome = await store.handlePickedImage(.loaded(data), context: context, session: currentSession())
            if case .success(let response) = outcome {
                captionDraft = ""
                onUploadCompleted?(response)
            }
        } catch is CancellationError {
            _ = await store.handlePickedImage(.cancelled, context: context, session: currentSession())
        } catch {
            _ = await store.handlePickedImage(
                .failed("Failed to load selected photo: \(error.localizedDescription)"),
                context: context,
                session: currentSession()
            )
        }
    }
    #endif
}
