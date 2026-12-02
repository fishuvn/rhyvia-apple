import Foundation
import Testing
@testable import RhyviaCore
@testable import RhyviaNetworking

private actor MockHTTPDataLoader: HTTPDataLoader {
    struct RecordedRequest: Sendable {
        let url: URL?
        let method: String?
        let headers: [String: String]
        let httpShouldHandleCookies: Bool
        let bodySize: Int
    }

    private let handler: @Sendable (URLRequest, Int) async throws -> (Int, Data)
    private var callIndex = 0
    private var recorded: [RecordedRequest] = []

    init(handler: @escaping @Sendable (URLRequest, Int) async throws -> (Int, Data)) {
        self.handler = handler
    }

    func requests() -> [RecordedRequest] {
        recorded
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        callIndex += 1
        recorded.append(
            RecordedRequest(
                url: request.url,
                method: request.httpMethod,
                headers: request.allHTTPHeaderFields ?? [:],
                httpShouldHandleCookies: request.httpShouldHandleCookies,
                bodySize: request.httpBody?.count ?? 0
            )
        )
        let (status, payload) = try await handler(request, callIndex)
        guard let url = request.url ?? URL(string: "https://example.invalid"),
              let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else {
            throw URLError(.badURL)
        }
        return (payload, response)
    }
}

@Suite("M8 MediaAPIClient, SupabaseErrorMapper 410 & MediaImageCache")
struct MediaAPIClientTests {
    private let env = RhyviaEnvironment(
        name: "staging",
        webOrigin: "https://rhyvia-staging.vercel.app",
        supabaseURL: "https://dfngybicrsbgbdwcefin.supabase.co",
        supabaseAnonKey: "test-anon-key",
        oauthCallbackScheme: "rhyvia-staging"
    )
    private let sampleMediaID = "33333333-3333-4333-8333-333333333333"
    private let sampleRequestID = "11111111-1111-4111-8111-111111111111"
    private let sampleEntityID = "22222222-2222-4222-8222-222222222222"

    private func loadCaseJSON(_ caseName: String) throws -> [String: Any] {
        let url = try #require(
            Bundle.module.url(
                forResource: "m8-media-contract-golden.v1",
                withExtension: "json",
                subdirectory: "Fixtures"
            )
        )
        let root = try #require(
            try JSONSerialization.jsonObject(with: try Data(contentsOf: url)) as? [String: Any]
        )
        let allCases = try #require(root["cases"] as? [String: Any])
        return try #require(allCases[caseName] as? [String: Any])
    }

    private func jsonData(from object: Any) throws -> Data {
        try JSONSerialization.data(withJSONObject: object)
    }

    @Test("uploadMediaPipeline coordinates authorize -> PUT -> complete without leaking credentials to R2")
    func uploadPipelineSuccessAndZeroAuthLeak() async throws {
        let loader = try makeUploadPipelineLoader()
        let client = MediaAPIClient(loader: loader, environment: env, appVersion: "0.8.0")
        let phaseRecorder = PhaseRecorder()
        let input = MediaUploadPipelineInput(
            data: Data([0x52, 0x49, 0x46, 0x46, 0x01, 0x02]),
            mimeType: "image/webp",
            purpose: .venuePhoto,
            entityID: sampleEntityID,
            clientRequestID: sampleRequestID,
            caption: "maimai DX Prism cabinet row",
            photoType: "cabinet"
        )
        let outcome = try await client.uploadMediaPipeline(
            accessToken: "secret-jwt-token",
            input: input,
            onProgress: { phase in await phaseRecorder.append(phase) }
        )
        let completed = try outcome.get()
        #expect(completed.mediaID == sampleMediaID)
        #expect(completed.status == .ready)
        #expect(completed.variants.card != nil)
        #expect(await phaseRecorder.values() == [.authorizing, .uploading(0.15), .uploading(1.0), .finalizing])

        let recorded = await loader.requests()
        #expect(recorded.count == 3)
        #expect(recorded[0].headers["Authorization"] == "Bearer secret-jwt-token")
        #expect(recorded[2].headers["Authorization"] == "Bearer secret-jwt-token")
        verifyCleanPresignedPut(recorded[1])
    }

    private func makeUploadPipelineLoader() throws -> MockHTTPDataLoader {
        let authResponse = try #require(loadCaseJSON("upload_authorization_success")["response"])
        let completeResponse = try #require(loadCaseJSON("completion_success")["response"])
        let authResponseData = try jsonData(from: authResponse)
        let completeResponseData = try jsonData(from: completeResponse)
        let expectedMediaID = sampleMediaID
        return MockHTTPDataLoader { request, _ in
            let host = request.url?.host ?? ""
            let path = request.url?.path ?? ""
            if host.contains("r2.cloudflarestorage.com") {
                return (200, Data())
            }
            if path.hasSuffix("/api/v1/media/upload-authorizations") {
                return (201, authResponseData)
            }
            if path.hasSuffix("/api/v1/media/\(expectedMediaID)/complete") {
                return (200, completeResponseData)
            }
            return (404, Data())
        }
    }

    private func verifyCleanPresignedPut(_ putRequest: MockHTTPDataLoader.RecordedRequest) {
        #expect(putRequest.method == "PUT")
        #expect(!putRequest.httpShouldHandleCookies)
        let loweredHeaders = Dictionary(
            uniqueKeysWithValues: putRequest.headers.map { ($0.key.lowercased(), $0.value) }
        )
        #expect(loweredHeaders["authorization"] == nil)
        #expect(loweredHeaders["apikey"] == nil)
        #expect(loweredHeaders["cookie"] == nil)
        #expect(loweredHeaders["x-rhyvia-platform"] == nil)
        #expect(loweredHeaders["content-type"] == "image/webp")
    }

    @Test("MediaAPIClient maps validation, ownership, expired upload, missing object, and private denial errors")
    func goldenErrorContractParity() async throws {
        let loader = try makeGoldenErrorLoader()
        let client = MediaAPIClient(loader: loader, environment: env, appVersion: "0.8.0")
        let validReq = MediaUploadAuthorizationRequest(
            purpose: .venuePhoto,
            mimeType: "image/webp",
            byteSize: 1024,
            clientRequestID: sampleRequestID,
            entityID: sampleEntityID
        )

        assertFailure(
            try await client.authorizeUpload(accessToken: "jwt", request: validReq),
            code: .validationError,
            retryable: false
        )
        assertFailure(
            try await client.completeUpload(accessToken: "jwt", mediaID: sampleMediaID),
            code: .forbidden,
            retryable: false
        )
        assertFailure(
            try await client.completeUpload(accessToken: "jwt", mediaID: sampleMediaID),
            code: .uploadExpired,
            retryable: true
        )
        assertFailure(
            try await client.completeUpload(accessToken: "jwt", mediaID: sampleMediaID),
            code: .notFound,
            retryable: false
        )
        assertFailure(
            try await client.resolveMediaURL(accessToken: "jwt", mediaID: sampleMediaID, variant: .detail),
            code: .forbidden,
            retryable: false
        )
    }

    @Test("SupabaseErrorMapper maps HTTP 410 and UPLOAD_EXPIRED code with retryable true")
    func supabaseErrorMapperUploadExpired() throws {
        let expiredBody = try jsonData(from: try #require(loadCaseJSON("expired_upload_authorization")["response"]))
        let mapperHTTP410 = SupabaseErrorMapper.mapError(httpStatus: 410, data: expiredBody, fallbackLabel: "media")
        #expect(mapperHTTP410.code == .uploadExpired)
        #expect(mapperHTTP410.retryable)

        let mapperCodeSignal = SupabaseErrorMapper.mapStructured(
            httpStatus: 400,
            pgCode: "UPLOAD_EXPIRED",
            rawMessage: "expired",
            fallbackLabel: "media"
        )
        #expect(mapperCodeSignal.code == .uploadExpired)
        #expect(mapperCodeSignal.retryable)
    }

    private func makeGoldenErrorLoader() throws -> MockHTTPDataLoader {
        let validationBody = try jsonData(from: try #require(loadCaseJSON("validation_failure")["response"]))
        let ownershipBody = try jsonData(from: try #require(loadCaseJSON("ownership_failure")["response"]))
        let expiredBody = try jsonData(from: try #require(loadCaseJSON("expired_upload_authorization")["response"]))
        let missingBody = try jsonData(from: try #require(loadCaseJSON("missing_object")["completeResponse"]))
        let privateBody = try jsonData(from: try #require(loadCaseJSON("private_media_access_denial")["response"]))
        return MockHTTPDataLoader { _, index in
            switch index {
            case 1: return (400, validationBody)
            case 2: return (403, ownershipBody)
            case 3: return (410, expiredBody)
            case 4: return (404, missingBody)
            default: return (403, privateBody)
            }
        }
    }

    @Test("Handles duplicate completion, deletion success/retry/missing-object, and URL resolution")
    func duplicateCompletionDeletionAndResolve() async throws {
        let dupBody = try jsonData(from: try #require(loadCaseJSON("duplicate_completion")["response"]))
        let delSuccessBody = try jsonData(from: try #require(loadCaseJSON("deletion_success")["response"]))
        let delRetryBody = try jsonData(from: try #require(loadCaseJSON("deletion_retry")["response"]))
        let delMissingBody = try jsonData(from: try #require(loadCaseJSON("missing_object")["deleteResponse"]))
        let resolveJSON = #"{"mediaId":"33333333-3333-4333-8333-333333333333","variant":"card","#
            + #""visibility":"public","url":"https://media-staging.rhyvia.app/card.webp","#
            + #""cacheControl":"public, max-age=31536000, immutable"}"#
        let resolveBody = Data(resolveJSON.utf8)

        let loader = MockHTTPDataLoader { _, index in
            switch index {
            case 1: return (200, dupBody)
            case 2: return (200, delSuccessBody)
            case 3: return (202, delRetryBody)
            case 4: return (200, delMissingBody)
            default: return (200, resolveBody)
            }
        }
        let client = MediaAPIClient(loader: loader, environment: env, appVersion: "0.8.0")

        let dup = try await client.completeUpload(accessToken: "jwt", mediaID: sampleMediaID).get()
        #expect(dup.idempotentReplay)

        let delOK = try await client.deleteMedia(accessToken: "jwt", mediaID: sampleMediaID).get()
        #expect(delOK.deletionStatus == .deleted)
        #expect(!delOK.retryable)

        let delQueued = try await client.deleteMedia(accessToken: "jwt", mediaID: sampleMediaID).get()
        #expect(delQueued.deletionStatus == .queued)
        #expect(delQueued.retryable)

        let delMissing = try await client.deleteMedia(accessToken: "jwt", mediaID: sampleMediaID).get()
        #expect(delMissing.deletionStatus == .deleted)
        #expect(delMissing.idempotentReplay)

        let resolved = try await client.resolveMediaURL(accessToken: nil, mediaID: sampleMediaID, variant: .card).get()
        #expect(resolved.variant == .card)
        #expect(resolved.visibility == .publicVisibility)
        let reqs = await loader.requests()
        #expect(reqs[4].url?.query == "variant=card")
    }

    @Test("Pipeline propagates presigned PUT failures explicitly and honors Task cancellation")
    func pipelineFailureAndCancellation() async throws {
        let authBody = try jsonData(from: try #require(loadCaseJSON("upload_authorization_success")["response"]))
        let failingLoader = MockHTTPDataLoader { request, _ in
            if request.url?.host?.contains("r2.cloudflarestorage.com") == true {
                return (500, Data("InternalError".utf8))
            }
            return (201, authBody)
        }
        let failingClient = MediaAPIClient(loader: failingLoader, environment: env, appVersion: "0.8.0")
        let input = MediaUploadPipelineInput(
            data: Data([0x01, 0x02, 0x03]),
            mimeType: "image/webp",
            purpose: .venuePhoto,
            entityID: sampleEntityID,
            clientRequestID: sampleRequestID
        )
        let putFailure = try await failingClient.uploadMediaPipeline(accessToken: "jwt", input: input)
        if case .failure(let error) = putFailure {
            #expect(error.code == .unavailable)
            #expect(error.retryable)
        } else {
            Issue.record("Expected explicit failure when presigned PUT fails")
        }
        #expect((await failingLoader.requests()).count == 2)

        let cancelLoader = MockHTTPDataLoader { _, _ in
            try await Task.sleep(nanoseconds: 500_000_000)
            return (201, authBody)
        }
        let cancelClient = MediaAPIClient(loader: cancelLoader, environment: env, appVersion: "0.8.0")
        let task = Task {
            try await cancelClient.uploadMediaPipeline(accessToken: "jwt", input: input)
        }
        task.cancel()
        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
    }

    private func assertFailure<T>(
        _ result: Result<T, AppError>,
        code: CanonicalErrorCode,
        retryable: Bool
    ) {
        if case .failure(let error) = result {
            #expect(error.code == code)
            #expect(error.retryable == retryable)
        } else {
            Issue.record("Expected failure with code \(code.rawValue)")
        }
    }
}

@Suite("M8 MediaImageCache Privacy & Eviction")
struct MediaImageCacheTests {
    @Test("MediaImageCache enforces bounds, refuses private/signed URLs, invalidates, and clears all")
    func mediaImageCachePrivacyAndBounds() async throws {
        let cache = MediaImageCache(maxEntries: 2, maxBytes: 10)
        let publicURL = try #require(URL(string: "https://media-staging.rhyvia.app/m/vp/1/card.webp"))
        let signedURL = try #require(
            URL(string: "https://example.r2.cloudflarestorage.com/obj.webp?X-Amz-Signature=deadbeef")
        )
        let tokenURL = try #require(URL(string: "https://media-staging.rhyvia.app/private?token=abc"))

        #expect(await !cache.store(Data([1, 2, 3]), forKey: "priv", url: publicURL, visibility: .privateVisibility))
        #expect(await !cache.store(Data([1, 2, 3]), forKey: signedURL.absoluteString, url: signedURL))
        #expect(await !cache.store(Data([1, 2, 3]), forKey: tokenURL.absoluteString, url: tokenURL))
        #expect(await cache.entryCount == 0)

        #expect(await cache.store(Data([1, 2, 3, 4]), forKey: "k1", url: publicURL))
        #expect(await cache.store(Data([5, 6, 7, 8]), forKey: "k2", url: publicURL))
        #expect(await cache.data(forKey: "k1") == Data([1, 2, 3, 4]))
        // Touching k1 makes k2 the LRU entry; inserting k3 (4 bytes) exceeds maxBytes (10) and maxEntries (2).
        #expect(await cache.store(Data([9, 10, 11, 12]), forKey: "k3", url: publicURL))
        #expect(await cache.data(forKey: "k2") == nil)
        #expect(await cache.data(forKey: "k1") == Data([1, 2, 3, 4]))
        #expect(await cache.data(forKey: "k3") == Data([9, 10, 11, 12]))

        await cache.invalidate(key: "k1")
        #expect(await cache.data(forKey: "k1") == nil)
        #expect(await cache.entryCount == 1)

        await cache.clearAll()
        #expect(await cache.entryCount == 0)
        #expect(await cache.totalBytes == 0)
    }
}

private actor PhaseRecorder {
    private var phases: [MediaUploadPipelinePhase] = []

    func append(_ phase: MediaUploadPipelinePhase) {
        phases.append(phase)
    }

    func values() -> [MediaUploadPipelinePhase] {
        phases
    }
}
