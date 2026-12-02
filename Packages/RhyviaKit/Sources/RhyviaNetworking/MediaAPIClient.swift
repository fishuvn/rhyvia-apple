import Foundation
import RhyviaCore

public enum MediaUploadPipelinePhase: Equatable, Sendable {
    case authorizing
    case uploading(Double)
    case finalizing
}

public struct MediaUploadPipelineInput: Equatable, Sendable {
    public let data: Data
    public let mimeType: String
    public let purpose: MediaPurpose
    public let entityID: String?
    public let clientRequestID: String
    public let caption: String?
    public let photoType: String?
    public let cabinetID: String?

    public init(
        data: Data,
        mimeType: String,
        purpose: MediaPurpose,
        entityID: String? = nil,
        clientRequestID: String = UUIDValidator.newID(),
        caption: String? = nil,
        photoType: String? = nil,
        cabinetID: String? = nil
    ) {
        self.data = data
        self.mimeType = mimeType
        self.purpose = purpose
        self.entityID = entityID
        self.clientRequestID = clientRequestID
        self.caption = caption
        self.photoType = photoType
        self.cabinetID = cabinetID
    }
}

public protocol MediaRemoteDataSource: Sendable {
    func authorizeUpload(
        accessToken: String,
        request: MediaUploadAuthorizationRequest
    ) async throws -> Result<MediaUploadAuthorizationResponse, AppError>

    func uploadBytes(
        to grant: MediaUploadGrant,
        data: Data,
        contentType: String
    ) async throws -> Result<Void, AppError>

    func completeUpload(
        accessToken: String,
        mediaID: String,
        request: MediaCompleteUploadRequest
    ) async throws -> Result<MediaCompleteUploadResponse, AppError>

    func resolveMediaURL(
        accessToken: String?,
        mediaID: String,
        variant: MediaImageVariant?
    ) async throws -> Result<MediaResolvedURLResponse, AppError>

    func deleteMedia(
        accessToken: String,
        mediaID: String
    ) async throws -> Result<MediaDeleteResponse, AppError>

    func uploadMediaPipeline(
        accessToken: String,
        input: MediaUploadPipelineInput,
        onProgress: (@Sendable (MediaUploadPipelinePhase) async -> Void)?
    ) async throws -> Result<MediaCompleteUploadResponse, AppError>
}

/// RHYVIA M8 Media API client.
/// Talks to `/api/v1/media/*` on `webOrigin` with user Bearer tokens and uploads binary bytes
/// directly to presigned Cloudflare R2 URLs using ONLY grant-specified headers (zero credential leakage).
public struct MediaAPIClient: MediaRemoteDataSource, Sendable {
    private static let blockedPresignedHeaderNames: Set<String> = [
        "authorization",
        "apikey",
        "cookie",
        "x-rhyvia-platform",
        "x-rhyvia-app-version",
    ]

    private let loader: any HTTPDataLoader
    private let environment: RhyviaEnvironment
    private let appVersion: String

    public init(
        loader: any HTTPDataLoader = URLSession.shared,
        environment: RhyviaEnvironment,
        appVersion: String
    ) {
        self.loader = loader
        self.environment = environment
        self.appVersion = appVersion
    }

    public func authorizeUpload(
        accessToken: String,
        request: MediaUploadAuthorizationRequest
    ) async throws -> Result<MediaUploadAuthorizationResponse, AppError> {
        if let validationFailure = validateAuthorizeRequest(accessToken: accessToken, request: request) {
            return .failure(validationFailure)
        }
        guard let url = environment.mediaUploadAuthorizationsURL else {
            return .failure(AppError(code: .validationError, message: "Invalid media authorization endpoint URL."))
        }
        let body: Data
        do {
            body = try JSONEncoder().encode(request)
        } catch {
            return .failure(AppError(code: .internalError, message: "Failed to encode upload authorization request."))
        }
        var urlRequest = makeAuthenticatedAPIRequest(url: url, method: "POST", accessToken: accessToken)
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = body
        return try await performJSONRequest(
            urlRequest,
            as: MediaUploadAuthorizationResponse.self,
            resourceLabel: "media upload authorization"
        )
    }

    public func uploadBytes(
        to grant: MediaUploadGrant,
        data: Data,
        contentType: String
    ) async throws -> Result<Void, AppError> {
        try Task.checkCancellation()
        guard !data.isEmpty else {
            return .failure(AppError(code: .validationError, message: "Upload image payload is empty."))
        }
        guard grant.method.uppercased() == "PUT" else {
            return .failure(AppError(code: .validationError, message: "Unsupported upload grant HTTP method."))
        }
        guard let url = URL(string: grant.url), url.scheme?.lowercased() == "https" else {
            return .failure(AppError(code: .validationError, message: "Presigned upload URL must use HTTPS."))
        }
        let request = makePresignedPutRequest(url: url, grant: grant, data: data, contentType: contentType)
        return try await executePresignedPut(request)
    }

    public func completeUpload(
        accessToken: String,
        mediaID: String,
        request: MediaCompleteUploadRequest = MediaCompleteUploadRequest()
    ) async throws -> Result<MediaCompleteUploadResponse, AppError> {
        guard !accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(AppError(code: .unauthenticated, message: "Sign in to complete media upload."))
        }
        guard UUIDValidator.isValid(mediaID), let url = environment.mediaCompleteURL(mediaID: mediaID) else {
            return .failure(AppError(code: .validationError, message: "Invalid media identifier."))
        }
        let body: Data
        do {
            body = try JSONEncoder().encode(request)
        } catch {
            return .failure(AppError(code: .internalError, message: "Failed to encode upload completion request."))
        }
        var urlRequest = makeAuthenticatedAPIRequest(url: url, method: "POST", accessToken: accessToken)
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = body
        return try await performJSONRequest(
            urlRequest,
            as: MediaCompleteUploadResponse.self,
            resourceLabel: "media upload completion"
        )
    }

    public func resolveMediaURL(
        accessToken: String?,
        mediaID: String,
        variant: MediaImageVariant? = nil
    ) async throws -> Result<MediaResolvedURLResponse, AppError> {
        guard UUIDValidator.isValid(mediaID),
              let url = environment.mediaResolveURL(mediaID: mediaID, variant: variant) else {
            return .failure(AppError(code: .validationError, message: "Invalid media identifier."))
        }
        let urlRequest = makeAuthenticatedAPIRequest(url: url, method: "GET", accessToken: accessToken)
        return try await performJSONRequest(
            urlRequest,
            as: MediaResolvedURLResponse.self,
            resourceLabel: "media URL resolution"
        )
    }

    public func deleteMedia(
        accessToken: String,
        mediaID: String
    ) async throws -> Result<MediaDeleteResponse, AppError> {
        guard !accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(AppError(code: .unauthenticated, message: "Sign in to delete media."))
        }
        guard UUIDValidator.isValid(mediaID), let url = environment.mediaDeleteURL(mediaID: mediaID) else {
            return .failure(AppError(code: .validationError, message: "Invalid media identifier."))
        }
        let urlRequest = makeAuthenticatedAPIRequest(url: url, method: "DELETE", accessToken: accessToken)
        return try await performJSONRequest(
            urlRequest,
            as: MediaDeleteResponse.self,
            resourceLabel: "media deletion"
        )
    }

    public func uploadMediaPipeline(
        accessToken: String,
        input: MediaUploadPipelineInput,
        onProgress: (@Sendable (MediaUploadPipelinePhase) async -> Void)? = nil
    ) async throws -> Result<MediaCompleteUploadResponse, AppError> {
        try Task.checkCancellation()
        await onProgress?(.authorizing)
        let authRequest = MediaUploadAuthorizationRequest(
            purpose: input.purpose,
            mimeType: input.mimeType,
            byteSize: input.data.count,
            clientRequestID: input.clientRequestID,
            entityID: input.entityID
        )
        let authResult = try await authorizeUpload(accessToken: accessToken, request: authRequest)
        let auth: MediaUploadAuthorizationResponse
        switch authResult {
        case .success(let granted): auth = granted
        case .failure(let error): return .failure(error)
        }
        try Task.checkCancellation()
        await onProgress?(.uploading(0.15))
        if case .failure(let putError) = try await uploadBytes(
            to: auth.upload,
            data: input.data,
            contentType: input.mimeType
        ) {
            return .failure(putError)
        }
        try Task.checkCancellation()
        await onProgress?(.uploading(1.0))
        await onProgress?(.finalizing)
        let completeRequest = MediaCompleteUploadRequest(
            clientRequestID: input.clientRequestID,
            caption: input.caption,
            photoType: input.photoType,
            cabinetID: input.cabinetID
        )
        return try await completeUpload(accessToken: accessToken, mediaID: auth.mediaID, request: completeRequest)
    }

    private func makePresignedPutRequest(
        url: URL,
        grant: MediaUploadGrant,
        data: Data,
        contentType: String
    ) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.timeoutInterval = 60
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.httpShouldHandleCookies = false
        request.httpBody = data
        var hasContentType = false
        for (headerName, headerValue) in grant.headers {
            let lowered = headerName.lowercased()
            if Self.blockedPresignedHeaderNames.contains(lowered) { continue }
            if lowered == "content-type" { hasContentType = true }
            request.setValue(headerValue, forHTTPHeaderField: headerName)
        }
        if !hasContentType {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        return request
    }
}

private extension MediaAPIClient {
    func validateAuthorizeRequest(
        accessToken: String,
        request: MediaUploadAuthorizationRequest
    ) -> AppError? {
        if accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return AppError(code: .unauthenticated, message: "Sign in to upload media.")
        }
        if !UUIDValidator.isValid(request.clientRequestID) {
            return AppError(code: .validationError, message: "Invalid client request identifier.")
        }
        if let entityID = request.entityID, !UUIDValidator.isValid(entityID) {
            return AppError(code: .validationError, message: "Invalid target entity identifier.")
        }
        if let policyMessage = MediaPolicy.validateUpload(
            purpose: request.purpose,
            mimeType: request.mimeType,
            byteSize: request.byteSize
        ) {
            return AppError(code: .validationError, message: policyMessage)
        }
        return nil
    }

    func makeAuthenticatedAPIRequest(
        url: URL,
        method: String,
        accessToken: String?
    ) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ios", forHTTPHeaderField: "X-Rhyvia-Platform")
        request.setValue(appVersion, forHTTPHeaderField: "X-Rhyvia-App-Version")
        if let token = accessToken?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    func executePresignedPut(_ request: URLRequest) async throws -> Result<Void, AppError> {
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await loader.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CancellationError()
        } catch {
            return .failure(AppError(code: .unavailable, message: error.localizedDescription, retryable: true))
        }
        guard let http = response as? HTTPURLResponse else {
            let err = AppError(code: .unavailable, message: "Unexpected non-HTTP storage response.", retryable: true)
            return .failure(err)
        }
        guard (200..<300).contains(http.statusCode) else {
            return .failure(MediaAPIErrorMapper.mapPresignedPutError(http: http, data: data))
        }
        return .success(())
    }

    func performJSONRequest<T: Decodable & Sendable>(
        _ request: URLRequest,
        as type: T.Type,
        resourceLabel: String
    ) async throws -> Result<T, AppError> {
        try Task.checkCancellation()
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await loader.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CancellationError()
        } catch {
            return .failure(AppError(code: .unavailable, message: error.localizedDescription, retryable: true))
        }
        guard let http = response as? HTTPURLResponse else {
            return .failure(AppError(code: .unavailable, message: "Unexpected non-HTTP response.", retryable: true))
        }
        guard (200..<300).contains(http.statusCode) else {
            let mapped = MediaAPIErrorMapper.mapMediaAPIError(http: http, data: data, resourceLabel: resourceLabel)
            return .failure(mapped)
        }
        do {
            return .success(try JSONDecoder().decode(T.self, from: data))
        } catch {
            let err = AppError(code: .unavailable, message: "Received malformed \(resourceLabel) response.")
            return .failure(err)
        }
    }
}
