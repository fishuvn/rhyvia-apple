import Foundation

public enum MediaPurpose: String, CaseIterable, Codable, Equatable, Sendable {
    case venuePhoto = "venue_photo"
    case avatar
    case reportMedia = "report_media"
}

public enum MediaVisibility: String, CaseIterable, Codable, Equatable, Sendable {
    case publicVisibility = "public"
    case privateVisibility = "private"
}

public enum MediaImageVariant: String, CaseIterable, Codable, Equatable, Sendable {
    case thumb
    case card
    case detail
}

public enum MediaProcessingStatus: String, CaseIterable, Codable, Equatable, Sendable {
    case pendingUpload = "pending_upload"
    case processing
    case ready
    case failed
    case pendingDelete = "pending_delete"
    case deleted

    public var isDeliverable: Bool {
        self == .ready
    }

    public var isTerminal: Bool {
        self == .failed || self == .deleted
    }
}

public enum MediaDeletionStatus: String, CaseIterable, Codable, Equatable, Sendable {
    case active
    case queued
    case deleted
    case failed
}

public struct MediaVariantMap: Codable, Equatable, Sendable {
    public let thumb: String?
    public let card: String?
    public let detail: String?

    public init(thumb: String? = nil, card: String? = nil, detail: String? = nil) {
        self.thumb = thumb
        self.card = card
        self.detail = detail
    }

    public func pickDisplayURL(preferred: MediaImageVariant, fallbackURL: String? = nil) -> String? {
        let candidates: [String?]
        switch preferred {
        case .thumb:
            candidates = [thumb, card, detail, fallbackURL]
        case .card:
            candidates = [card, detail, thumb, fallbackURL]
        case .detail:
            candidates = [detail, card, thumb, fallbackURL]
        }
        for candidate in candidates {
            guard let trimmed = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty else {
                continue
            }
            return trimmed
        }
        return nil
    }
}

public struct MediaUploadAuthorizationRequest: Codable, Equatable, Sendable {
    public let purpose: MediaPurpose
    public let mimeType: String
    public let byteSize: Int
    public let clientRequestID: String
    public let entityID: String?

    enum CodingKeys: String, CodingKey {
        case purpose
        case mimeType
        case byteSize
        case clientRequestID = "clientRequestId"
        case entityID = "entityId"
    }

    public init(
        purpose: MediaPurpose,
        mimeType: String,
        byteSize: Int,
        clientRequestID: String = UUIDValidator.newID(),
        entityID: String? = nil
    ) {
        self.purpose = purpose
        self.mimeType = mimeType
        self.byteSize = byteSize
        self.clientRequestID = clientRequestID
        self.entityID = entityID
    }
}

public struct MediaUploadGrant: Codable, Equatable, Sendable {
    public let method: String
    public let url: String
    public let headers: [String: String]
    public let expiresAt: String

    public init(
        method: String,
        url: String,
        headers: [String: String] = [:],
        expiresAt: String
    ) {
        self.method = method
        self.url = url
        self.headers = headers
        self.expiresAt = expiresAt
    }
}

public struct MediaUploadAuthorizationResponse: Codable, Equatable, Sendable {
    public let mediaID: String
    public let objectKey: String
    public let provider: String
    public let purpose: MediaPurpose
    public let visibility: MediaVisibility
    public let status: MediaProcessingStatus
    public let maxBytes: Int
    public let upload: MediaUploadGrant

    enum CodingKeys: String, CodingKey {
        case mediaID = "mediaId"
        case objectKey
        case provider
        case purpose
        case visibility
        case status
        case maxBytes
        case upload
    }

    public init(
        mediaID: String,
        objectKey: String,
        provider: String,
        purpose: MediaPurpose,
        visibility: MediaVisibility,
        status: MediaProcessingStatus,
        maxBytes: Int,
        upload: MediaUploadGrant
    ) {
        self.mediaID = mediaID
        self.objectKey = objectKey
        self.provider = provider
        self.purpose = purpose
        self.visibility = visibility
        self.status = status
        self.maxBytes = maxBytes
        self.upload = upload
    }
}

public struct MediaCompleteUploadRequest: Codable, Equatable, Sendable {
    public let clientRequestID: String?
    public let caption: String?
    public let photoType: String?
    public let cabinetID: String?

    enum CodingKeys: String, CodingKey {
        case clientRequestID = "clientRequestId"
        case caption
        case photoType
        case cabinetID = "cabinetId"
    }

    public init(
        clientRequestID: String? = nil,
        caption: String? = nil,
        photoType: String? = nil,
        cabinetID: String? = nil
    ) {
        self.clientRequestID = clientRequestID
        self.caption = caption
        self.photoType = photoType
        self.cabinetID = cabinetID
    }
}

public struct MediaCompleteUploadResponse: Codable, Equatable, Sendable {
    public let mediaID: String
    public let status: MediaProcessingStatus
    public let visibility: MediaVisibility
    public let purpose: MediaPurpose
    public let mimeType: String
    public let byteSize: Int
    public let width: Int
    public let height: Int
    public let exifStripped: Bool
    public let canonicalURL: String?
    public let variants: MediaVariantMap
    public let expiresAt: String?
    public let idempotentReplay: Bool

    enum CodingKeys: String, CodingKey {
        case mediaID = "mediaId"
        case status
        case visibility
        case purpose
        case mimeType
        case byteSize
        case width
        case height
        case exifStripped
        case canonicalURL = "canonicalUrl"
        case variants
        case expiresAt
        case idempotentReplay
    }

    public init(
        mediaID: String,
        status: MediaProcessingStatus,
        visibility: MediaVisibility,
        purpose: MediaPurpose,
        mimeType: String,
        byteSize: Int,
        width: Int,
        height: Int,
        exifStripped: Bool,
        canonicalURL: String? = nil,
        variants: MediaVariantMap = MediaVariantMap(),
        expiresAt: String? = nil,
        idempotentReplay: Bool = false
    ) {
        self.mediaID = mediaID
        self.status = status
        self.visibility = visibility
        self.purpose = purpose
        self.mimeType = mimeType
        self.byteSize = byteSize
        self.width = width
        self.height = height
        self.exifStripped = exifStripped
        self.canonicalURL = canonicalURL
        self.variants = variants
        self.expiresAt = expiresAt
        self.idempotentReplay = idempotentReplay
    }
}

public struct MediaResolvedURLResponse: Codable, Equatable, Sendable {
    public let mediaID: String
    public let variant: MediaImageVariant
    public let visibility: MediaVisibility
    public let url: String
    public let cacheControl: String
    public let expiresAt: String?

    enum CodingKeys: String, CodingKey {
        case mediaID = "mediaId"
        case variant
        case visibility
        case url
        case cacheControl
        case expiresAt
    }

    public init(
        mediaID: String,
        variant: MediaImageVariant,
        visibility: MediaVisibility,
        url: String,
        cacheControl: String,
        expiresAt: String? = nil
    ) {
        self.mediaID = mediaID
        self.variant = variant
        self.visibility = visibility
        self.url = url
        self.cacheControl = cacheControl
        self.expiresAt = expiresAt
    }
}

public struct MediaDeleteResponse: Codable, Equatable, Sendable {
    public let mediaID: String
    public let deletionStatus: MediaDeletionStatus
    public let retryable: Bool
    public let idempotentReplay: Bool

    enum CodingKeys: String, CodingKey {
        case mediaID = "mediaId"
        case deletionStatus
        case retryable
        case idempotentReplay
    }

    public init(
        mediaID: String,
        deletionStatus: MediaDeletionStatus,
        retryable: Bool,
        idempotentReplay: Bool
    ) {
        self.mediaID = mediaID
        self.deletionStatus = deletionStatus
        self.retryable = retryable
        self.idempotentReplay = idempotentReplay
    }
}

public enum MediaPolicy: Sendable {
    public static let approvedVariants: [MediaImageVariant] = [.thumb, .card, .detail]
    public static let thumbMaxDimensionPx = 240
    public static let cardMaxDimensionPx = 640
    public static let detailMaxDimensionPx = 1600
    public static let avatarMaxBytes = 4 * 1024 * 1024
    public static let venuePhotoMaxBytes = 8 * 1024 * 1024
    public static let reportMediaMaxBytes = 8 * 1024 * 1024
    public static let maxImageDimensionPx = 8192
    public static let maxImagePixels = 25_000_000
    public static let allowedMimeTypes: Set<String> = [
        "image/jpeg",
        "image/png",
        "image/webp",
        "image/avif",
    ]

    public static func maxDimensionPx(for variant: MediaImageVariant) -> Int {
        switch variant {
        case .thumb: thumbMaxDimensionPx
        case .card: cardMaxDimensionPx
        case .detail: detailMaxDimensionPx
        }
    }

    public static func maxUploadBytes(for purpose: MediaPurpose) -> Int {
        switch purpose {
        case .avatar: avatarMaxBytes
        case .venuePhoto: venuePhotoMaxBytes
        case .reportMedia: reportMediaMaxBytes
        }
    }

    public static func maxUploadDimensionPx(for purpose: MediaPurpose) -> Int {
        switch purpose {
        case .avatar: cardMaxDimensionPx
        case .venuePhoto, .reportMedia: detailMaxDimensionPx
        }
    }

    public static func allowedVariants(for purpose: MediaPurpose) -> [MediaImageVariant] {
        switch purpose {
        case .avatar: [.thumb, .card]
        case .venuePhoto: [.thumb, .card, .detail]
        case .reportMedia: [.card, .detail]
        }
    }

    public static func visibility(for purpose: MediaPurpose) -> MediaVisibility {
        switch purpose {
        case .avatar, .venuePhoto: .publicVisibility
        case .reportMedia: .privateVisibility
        }
    }

    public static func isAllowedMimeType(_ mimeType: String) -> Bool {
        allowedMimeTypes.contains(mimeType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    public static func validateUpload(purpose: MediaPurpose, mimeType: String, byteSize: Int) -> String? {
        if !isAllowedMimeType(mimeType) {
            return "Unsupported image format. Use JPEG, PNG, WebP, or AVIF."
        }
        let maxBytes = maxUploadBytes(for: purpose)
        if byteSize <= 0 || byteSize > maxBytes {
            let maxMB = maxBytes / (1024 * 1024)
            return "Image size must be between 1 byte and \(maxMB) MB."
        }
        return nil
    }
}
