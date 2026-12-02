import Foundation
import Testing
@testable import RhyviaCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(ImageIO)
import ImageIO
#endif

private struct M8GoldenDocument: Decodable {
    let schemaVersion: String
    let milestone: String
    let variantPolicy: M8GoldenVariantPolicy
    let cases: M8GoldenCases
}

private struct M8GoldenVariantPolicy: Decodable {
    let approvedVariants: [MediaImageVariant]
    let maxDimensionPx: [String: Int]
    let purposeVariants: [String: [MediaImageVariant]]
    let maxUploadBytes: [String: Int]
    let allowedMimeTypes: [String]
}

private struct M8GoldenCases: Decodable {
    let uploadAuthorizationSuccess: M8AuthSuccessCase
    let completionSuccess: M8CompletionSuccessCase
    let validationFailure: M8ErrorCase
    let ownershipFailure: M8ErrorCase
    let expiredUploadAuthorization: M8ErrorCase
    let duplicateCompletion: M8DuplicateCompletionCase
    let processingStates: M8ProcessingStatesCase
    let deletionSuccess: M8DeleteCase
    let deletionRetry: M8DeleteCase
    let missingObject: M8MissingObjectCase
    let privateMediaAccessDenial: M8ErrorCase

    enum CodingKeys: String, CodingKey {
        case uploadAuthorizationSuccess = "upload_authorization_success"
        case completionSuccess = "completion_success"
        case validationFailure = "validation_failure"
        case ownershipFailure = "ownership_failure"
        case expiredUploadAuthorization = "expired_upload_authorization"
        case duplicateCompletion = "duplicate_completion"
        case processingStates = "processing_states"
        case deletionSuccess = "deletion_success"
        case deletionRetry = "deletion_retry"
        case missingObject = "missing_object"
        case privateMediaAccessDenial = "private_media_access_denial"
    }
}

private struct M8AuthSuccessCase: Decodable {
    let request: MediaUploadAuthorizationRequest
    let httpStatus: Int
    let response: MediaUploadAuthorizationResponse
}

private struct M8CompletionSuccessCase: Decodable {
    let request: MediaCompleteUploadRequest
    let httpStatus: Int
    let response: MediaCompleteUploadResponse
}

private struct M8DuplicateCompletionCase: Decodable {
    let httpStatus: Int
    let response: MediaCompleteUploadResponse
}

private struct M8ErrorPayload: Decodable {
    let code: String
    let error: String
    let retryable: Bool
}

private struct M8ErrorCase: Decodable {
    let httpStatus: Int
    let expectedCanonicalCode: String
    let retryable: Bool
    let response: M8ErrorPayload
}

private struct M8ProcessingStatesCase: Decodable {
    let allowedStates: [MediaProcessingStatus]
    let deliverableStates: [MediaProcessingStatus]
    let terminalStates: [MediaProcessingStatus]
}

private struct M8DeleteCase: Decodable {
    let httpStatus: Int
    let response: MediaDeleteResponse
}

private struct M8MissingObjectCase: Decodable {
    let completeHttpStatus: Int
    let completeExpectedCanonicalCode: String
    let completeResponse: M8ErrorPayload
    let deleteHttpStatus: Int
    let deleteResponse: MediaDeleteResponse
}

@Suite("M8 Media Golden Contract & NativeImagePreparer")
struct M8MediaContractGoldenTests {
    private func loadGolden() throws -> M8GoldenDocument {
        let url = try #require(
            Bundle.module.url(
                forResource: "m8-media-contract-golden.v1",
                withExtension: "json",
                subdirectory: "Fixtures"
            )
        )
        return try JSONDecoder().decode(M8GoldenDocument.self, from: try Data(contentsOf: url))
    }

    @Test("MediaPolicy matches shared M8 variant policy limits and MIME allowlist")
    func variantPolicyParity() throws {
        let doc = try loadGolden()
        #expect(doc.milestone == "M8")
        #expect(MediaPolicy.approvedVariants == doc.variantPolicy.approvedVariants)
        #expect(MediaPolicy.maxDimensionPx(for: .thumb) == doc.variantPolicy.maxDimensionPx["thumb"])
        #expect(MediaPolicy.maxDimensionPx(for: .card) == doc.variantPolicy.maxDimensionPx["card"])
        #expect(MediaPolicy.maxDimensionPx(for: .detail) == doc.variantPolicy.maxDimensionPx["detail"])
        #expect(MediaPolicy.allowedVariants(for: .avatar) == doc.variantPolicy.purposeVariants["avatar"])
        #expect(MediaPolicy.allowedVariants(for: .venuePhoto) == doc.variantPolicy.purposeVariants["venue_photo"])
        #expect(MediaPolicy.allowedVariants(for: .reportMedia) == doc.variantPolicy.purposeVariants["report_media"])
        #expect(MediaPolicy.maxUploadBytes(for: .avatar) == doc.variantPolicy.maxUploadBytes["avatar"])
        #expect(MediaPolicy.maxUploadBytes(for: .venuePhoto) == doc.variantPolicy.maxUploadBytes["venue_photo"])
        #expect(MediaPolicy.maxUploadBytes(for: .reportMedia) == doc.variantPolicy.maxUploadBytes["report_media"])
        #expect(MediaPolicy.allowedMimeTypes == Set(doc.variantPolicy.allowedMimeTypes))
        #expect(MediaPolicy.validateUpload(purpose: .avatar, mimeType: "image/svg+xml", byteSize: 512) != nil)
        #expect(MediaPolicy.validateUpload(purpose: .avatar, mimeType: "image/jpeg", byteSize: 5_000_000) != nil)
        #expect(MediaPolicy.validateUpload(purpose: .venuePhoto, mimeType: "image/webp", byteSize: 524_288) == nil)
    }

    @Test("All 11 M8 golden contract cases decode cleanly and match canonical models")
    func allElevenGoldenContractCases() throws {
        let cases = try loadGolden().cases

        #expect(cases.uploadAuthorizationSuccess.httpStatus == 201)
        #expect(cases.uploadAuthorizationSuccess.request.purpose == .venuePhoto)
        #expect(cases.uploadAuthorizationSuccess.response.status == .pendingUpload)
        #expect(cases.uploadAuthorizationSuccess.response.visibility == .publicVisibility)
        #expect(cases.uploadAuthorizationSuccess.response.upload.method == "PUT")

        let completed = cases.completionSuccess.response
        #expect(cases.completionSuccess.httpStatus == 200)
        #expect(completed.status == .ready)
        #expect(completed.exifStripped)
        #expect(!completed.idempotentReplay)
        #expect(completed.variants.pickDisplayURL(preferred: .thumb) == completed.variants.thumb)
        #expect(completed.variants.pickDisplayURL(preferred: .card) == completed.variants.card)
        #expect(completed.variants.pickDisplayURL(preferred: .detail) == completed.variants.detail)

        #expect(cases.duplicateCompletion.httpStatus == 200)
        #expect(cases.duplicateCompletion.response.idempotentReplay)

        #expect(cases.deletionSuccess.httpStatus == 200)
        #expect(cases.deletionSuccess.response.deletionStatus == .deleted)
        #expect(!cases.deletionSuccess.response.retryable)

        #expect(cases.deletionRetry.httpStatus == 202)
        #expect(cases.deletionRetry.response.deletionStatus == .queued)
        #expect(cases.deletionRetry.response.retryable)

        #expect(cases.missingObject.completeHttpStatus == 404)
        #expect(CanonicalErrorCode(rawValue: cases.missingObject.completeExpectedCanonicalCode) == .notFound)
        #expect(cases.missingObject.deleteHttpStatus == 200)
        #expect(cases.missingObject.deleteResponse.idempotentReplay)
    }

    @Test("Golden error cases and processing states match canonical enums")
    func goldenErrorsAndProcessingStates() throws {
        let cases = try loadGolden().cases

        let errorVectors = [
            cases.validationFailure,
            cases.ownershipFailure,
            cases.expiredUploadAuthorization,
            cases.privateMediaAccessDenial,
        ]
        for vector in errorVectors {
            let parsedCode = CanonicalErrorCode(rawValue: vector.expectedCanonicalCode)
            #expect(parsedCode != nil)
            #expect(vector.response.code == vector.expectedCanonicalCode)
            #expect(vector.response.retryable == vector.retryable)
        }
        #expect(CanonicalErrorCode(rawValue: cases.expiredUploadAuthorization.expectedCanonicalCode) == .uploadExpired)
        #expect(cases.expiredUploadAuthorization.httpStatus == 410)
        #expect(cases.expiredUploadAuthorization.retryable)

        let states = cases.processingStates
        #expect(Set(states.allowedStates) == Set(MediaProcessingStatus.allCases))
        #expect(states.allowedStates.filter(\.isDeliverable) == states.deliverableStates)
        #expect(states.allowedStates.filter(\.isTerminal) == states.terminalStates)
    }

    @Test("PublicVenuePhoto remains backwards-compatible while supporting mediaID and variants")
    func publicVenuePhotoBackwardsCompatibility() throws {
        let legacyString = #"{"id":"p1","media_url":"https://rhyvia.app/legacy.jpg","#
            + #""photo_type":"atmosphere","is_cover":true,"created_at":"2026-11-01T00:00:00Z"}"#
        let legacy = try JSONDecoder().decode(PublicVenuePhoto.self, from: Data(legacyString.utf8))
        #expect(legacy.mediaID == nil)
        #expect(legacy.variants == nil)
        #expect(legacy.displayURL(preferred: .card) == "https://rhyvia.app/legacy.jpg")

        let modernString = #"{"id":"p2","media_id":"33333333-3333-4333-8333-333333333333","#
            + #""media_url":"https://media.rhyvia.app/src.webp","photo_type":"cabinet","#
            + #""is_cover":false,"created_at":"2026-12-02T00:00:00Z","variants":{"#
            + #""thumb":"https://media.rhyvia.app/t.webp","card":"https://media.rhyvia.app/c.webp","#
            + #""detail":"https://media.rhyvia.app/d.webp"}}"#
        let modern = try JSONDecoder().decode(PublicVenuePhoto.self, from: Data(modernString.utf8))
        #expect(modern.mediaID == "33333333-3333-4333-8333-333333333333")
        #expect(modern.displayURL(preferred: .thumb) == "https://media.rhyvia.app/t.webp")
        #expect(modern.displayURL(preferred: .card) == "https://media.rhyvia.app/c.webp")
        #expect(modern.displayURL(preferred: .detail) == "https://media.rhyvia.app/d.webp")

        let initCompatible = PublicVenuePhoto(id: "p3", mediaURL: "https://rhyvia.app/a.jpg")
        #expect(initCompatible.mediaID == nil)
        #expect(initCompatible.variants == nil)
    }

    @Test("NativeImagePreparer rejects empty or malformed input bytes")
    func preparerRejectsInvalidData() {
        let preparer = NativeImagePreparer()
        if case .failure(let emptyErr) = preparer.prepare(data: Data(), purpose: .venuePhoto) {
            #expect(emptyErr.code == .validationError)
        } else {
            Issue.record("Expected validation error for empty image data")
        }
        let junk = Data("not-an-image".utf8)
        if case .failure(let junkErr) = preparer.prepare(data: junk, purpose: .avatar) {
            #expect(junkErr.code == .validationError)
        } else {
            Issue.record("Expected validation error for malformed image data")
        }
    }

    #if canImport(CoreGraphics) && canImport(ImageIO)
    @Test("NativeImagePreparer resizes to purpose bounds, bakes orientation, and strips EXIF/GPS metadata")
    func preparerResizesAndStripsMetadata() throws {
        let sourceData = try makeSyntheticJPEGWithMetadata(width: 2400, height: 1200, orientation: 6)
        let preparer = NativeImagePreparer()

        let venueResult = preparer.prepare(data: sourceData, purpose: .venuePhoto)
        let preparedVenue = try venueResult.get()
        #expect(preparedVenue.exifStripped)
        #expect(preparedVenue.mimeType == "image/jpeg")
        #expect(preparedVenue.byteSize <= MediaPolicy.venuePhotoMaxBytes)
        #expect(max(preparedVenue.width, preparedVenue.height) <= MediaPolicy.detailMaxDimensionPx)
        // Orientation 6 rotates 90 degrees clockwise, swapping width & height.
        #expect(preparedVenue.height > preparedVenue.width)

        let avatarResult = preparer.prepare(data: sourceData, purpose: .avatar)
        let preparedAvatar = try avatarResult.get()
        #expect(max(preparedAvatar.width, preparedAvatar.height) <= MediaPolicy.cardMaxDimensionPx)
        #expect(preparedAvatar.byteSize <= MediaPolicy.avatarMaxBytes)

        let outputSource = try #require(CGImageSourceCreateWithData(preparedVenue.data as CFData, nil))
        let props = try #require(CGImageSourceCopyPropertiesAtIndex(outputSource, 0, nil) as? [CFString: Any])
        #expect(props[kCGImagePropertyGPSDictionary] == nil)
        #expect(props[kCGImagePropertyIPTCDictionary] == nil)
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(exif?[kCGImagePropertyExifUserComment] == nil)
        #expect(exif?[kCGImagePropertyExifDateTimeOriginal] == nil)
        #expect(exif?[kCGImagePropertyExifLensModel] == nil)
    }

    private func makeSyntheticJPEGWithMetadata(width: Int, height: Int, orientation: Int) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.noneSkipLast.rawValue
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            )
        )
        context.setFillColor(red: 0.78, green: 0.29, blue: 0.19, alpha: 1.0)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let cgImage = try #require(context.makeImage())

        let output = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(output as CFMutableData, "public.jpeg" as CFString, 1, nil)
        )
        let metadata: [CFString: Any] = [
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 35.6594,
                kCGImagePropertyGPSLongitude: 139.7016,
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifUserComment: "secret-camera-serial",
            ],
        ]
        CGImageDestinationAddImage(destination, cgImage, metadata as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }
    #endif
}
