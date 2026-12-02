import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(ImageIO)
import ImageIO
#endif

public enum PreparedImageOutputFormat: String, Equatable, Sendable {
    case auto
    case jpeg
    case png
}

public struct PreparedMediaImage: Equatable, Sendable {
    public let data: Data
    public let mimeType: String
    public let width: Int
    public let height: Int
    public let byteSize: Int
    public let exifStripped: Bool

    public init(
        data: Data,
        mimeType: String,
        width: Int,
        height: Int,
        exifStripped: Bool = true
    ) {
        self.data = data
        self.mimeType = mimeType
        self.width = width
        self.height = height
        self.byteSize = data.count
        self.exifStripped = exifStripped
    }
}

public protocol MediaImagePreparing: Sendable {
    func prepare(
        data: Data,
        purpose: MediaPurpose,
        outputFormat: PreparedImageOutputFormat
    ) -> Result<PreparedMediaImage, AppError>
}

public extension MediaImagePreparing {
    func prepare(data: Data, purpose: MediaPurpose) -> Result<PreparedMediaImage, AppError> {
        prepare(data: data, purpose: purpose, outputFormat: .auto)
    }
}

/// Bounded native image preparer using ImageIO + CoreGraphics.
/// Resizes down to purpose ceilings (1600px venue photos, 640px avatars), bakes EXIF orientation
/// into upright pixels, and re-encodes fresh JPEG/PNG bytes without EXIF/GPS metadata.
/// Uses zero FileManager timestamp or DiskSpace APIs (PrivacyInfo.xcprivacy clean).
public struct NativeImagePreparer: MediaImagePreparing, Sendable {
    private static let maxRawInputBytes = 64 * 1024 * 1024
    private static let jpegQualitySteps: [Double] = [0.85, 0.75, 0.65, 0.55]

    public init() {}

    public func prepare(
        data: Data,
        purpose: MediaPurpose,
        outputFormat: PreparedImageOutputFormat = .auto
    ) -> Result<PreparedMediaImage, AppError> {
        guard !data.isEmpty else {
            return .failure(AppError(code: .validationError, message: "Selected image data is empty."))
        }
        guard data.count <= Self.maxRawInputBytes else {
            return .failure(
                AppError(code: .validationError, message: "Selected image exceeds the 64 MB input ceiling.")
            )
        }
        #if canImport(ImageIO) && canImport(CoreGraphics)
        return prepareWithImageIO(data: data, purpose: purpose, outputFormat: outputFormat)
        #else
        return .failure(
            AppError(code: .unavailable, message: "Native image processing is unavailable on this platform.")
        )
        #endif
    }

    #if canImport(ImageIO) && canImport(CoreGraphics)
    private func prepareWithImageIO(
        data: Data,
        purpose: MediaPurpose,
        outputFormat: PreparedImageOutputFormat
    ) -> Result<PreparedMediaImage, AppError> {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return .failure(AppError(code: .validationError, message: "Unsupported or corrupted image file."))
        }
        guard let dims = readValidatedDimensions(from: source) else {
            return .failure(
                AppError(
                    code: .validationError,
                    message: "Image dimensions are invalid or exceed safety limits."
                )
            )
        }
        let targetMaxDimension = min(
            MediaPolicy.maxUploadDimensionPx(for: purpose),
            max(dims.width, dims.height)
        )
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: targetMaxDimension,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let rendered = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            return .failure(AppError(code: .validationError, message: "Unable to decode selected image."))
        }
        return encodeCleanImage(
            rendered,
            purpose: purpose,
            outputFormat: outputFormat
        )
    }

    private func readValidatedDimensions(from source: CGImageSource) -> (width: Int, height: Int)? {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let widthNumber = props[kCGImagePropertyPixelWidth] as? NSNumber,
              let heightNumber = props[kCGImagePropertyPixelHeight] as? NSNumber else {
            return nil
        }
        let pixelWidth = widthNumber.intValue
        let pixelHeight = heightNumber.intValue
        guard pixelWidth > 0,
              pixelHeight > 0,
              pixelWidth <= MediaPolicy.maxImageDimensionPx,
              pixelHeight <= MediaPolicy.maxImageDimensionPx else {
            return nil
        }
        let totalPixels = Int64(pixelWidth) * Int64(pixelHeight)
        guard totalPixels <= Int64(MediaPolicy.maxImagePixels) else {
            return nil
        }
        return (width: pixelWidth, height: pixelHeight)
    }

    private func encodeCleanImage(
        _ cgImage: CGImage,
        purpose: MediaPurpose,
        outputFormat: PreparedImageOutputFormat
    ) -> Result<PreparedMediaImage, AppError> {
        let maxBytes = MediaPolicy.maxUploadBytes(for: purpose)
        let prefersPNG = outputFormat == .png || (outputFormat == .auto && hasAlphaChannel(cgImage))

        if prefersPNG {
            if let pngData = encodeImage(cgImage, uti: "public.png" as CFString, quality: nil),
               pngData.count <= maxBytes {
                return .success(
                    PreparedMediaImage(
                        data: pngData,
                        mimeType: "image/png",
                        width: cgImage.width,
                        height: cgImage.height,
                        exifStripped: true
                    )
                )
            }
            if outputFormat == .png {
                return byteLimitFailure(maxBytes: maxBytes)
            }
        }

        for quality in Self.jpegQualitySteps {
            if let jpegData = encodeImage(cgImage, uti: "public.jpeg" as CFString, quality: quality),
               jpegData.count <= maxBytes {
                return .success(
                    PreparedMediaImage(
                        data: jpegData,
                        mimeType: "image/jpeg",
                        width: cgImage.width,
                        height: cgImage.height,
                        exifStripped: true
                    )
                )
            }
        }
        return byteLimitFailure(maxBytes: maxBytes)
    }

    private func encodeImage(_ cgImage: CGImage, uti: CFString, quality: Double?) -> Data? {
        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(mutableData as CFMutableData, uti, 1, nil) else {
            return nil
        }
        var properties: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: kCFNull as Any,
            kCGImagePropertyIPTCDictionary: kCFNull as Any,
            kCGImagePropertyTIFFDictionary: kCFNull as Any,
        ]
        if let quality {
            properties[kCGImageDestinationLossyCompressionQuality] = quality
        }
        // Adding a fresh CGImage with nulled GPS/IPTC/TIFF dictionaries strips sensitive camera & location tags.
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return mutableData as Data
    }

    private func hasAlphaChannel(_ cgImage: CGImage) -> Bool {
        switch cgImage.alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast, .alphaOnly:
            return true
        case .none, .noneSkipFirst, .noneSkipLast:
            return false
        @unknown default:
            return false
        }
    }

    private func byteLimitFailure(maxBytes: Int) -> Result<PreparedMediaImage, AppError> {
        let maxMB = maxBytes / (1024 * 1024)
        return .failure(
            AppError(
                code: .validationError,
                message: "Prepared image exceeds the \(maxMB) MB upload limit."
            )
        )
    }
    #endif
}
