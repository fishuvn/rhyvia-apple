import Foundation
import Testing
@testable import RhyviaCore
@testable import RhyviaNetworking

private struct MediaErrorCase {
    let status: Int
    let body: String
    let expectedCode: CanonicalErrorCode
    let expectedRetryable: Bool
    let expectedMessage: String
}

private actor MediaErrorHTTPLoader: HTTPDataLoader {
    private let status: Int
    private let body: Data

    init(status: Int, body: Data) {
        self.status = status
        self.body = body
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try #require(request.url)
        let response = try #require(
            HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)
        )
        return (body, response)
    }
}

@Suite("M8 Media Production Error Mapping")
struct MediaAPIErrorMapperTests {
    private let env = RhyviaEnvironment(
        name: "prod",
        webOrigin: "https://rhyvia.fishu.io.vn",
        supabaseURL: "https://dfngybicrsbgbdwcefin.supabase.co",
        supabaseAnonKey: "anon-key",
        oauthCallbackScheme: "rhyvia"
    )
    private let sampleMediaID = "33333333-3333-4333-8333-333333333333"

    @Test("Maps production media unconfigured, route mismatch, bucket collision, and maintenance errors")
    func mapsProductionMediaErrorCodes() async throws {
        let cases: [MediaErrorCase] = [
            MediaErrorCase(
                status: 503,
                body: #"{"code":"UNCONFIGURED","error":"Media pipeline unconfigured."}"#,
                expectedCode: .unavailable,
                expectedRetryable: false,
                expectedMessage: "Media pipeline unconfigured."
            ),
            MediaErrorCase(
                status: 503,
                body: #"{"code":"PRODUCTION_BUCKET_COLLISION","error":"Bucket collision.","retryable":false}"#,
                expectedCode: .unavailable,
                expectedRetryable: false,
                expectedMessage: "Bucket collision."
            ),
            MediaErrorCase(
                status: 409,
                body: #"{"code":"STORAGE_ROUTE_MISMATCH","error":"Bucket routing mismatch.","retryable":false}"#,
                expectedCode: .conflict,
                expectedRetryable: false,
                expectedMessage: "Bucket routing mismatch."
            ),
            MediaErrorCase(
                status: 503,
                body: #"{"error":{"code":"MAINTENANCE_MODE","message":"Uploads paused.","retryable":true},"#
                    + #""maintenance":{"active":true,"message":"Uploads paused."}}"#,
                expectedCode: .unavailable,
                expectedRetryable: true,
                expectedMessage: "Uploads paused."
            ),
        ]

        for item in cases {
            let loader = MediaErrorHTTPLoader(status: item.status, body: Data(item.body.utf8))
            let client = MediaAPIClient(loader: loader, environment: env, appVersion: "0.8.0")
            let result = try await client.deleteMedia(accessToken: "jwt", mediaID: sampleMediaID)
            if case .failure(let error) = result {
                #expect(error.code == item.expectedCode)
                #expect(error.retryable == item.expectedRetryable)
                #expect(error.message == item.expectedMessage)
            } else {
                Issue.record("Expected media error for HTTP \(item.status)")
            }
        }
    }
}
