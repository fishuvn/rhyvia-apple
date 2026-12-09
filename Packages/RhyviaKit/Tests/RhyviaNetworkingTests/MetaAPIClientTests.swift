import Foundation
import Testing
import RhyviaCore
import RhyviaNetworking

private actor MockHTTPDataLoader: HTTPDataLoader {
    let statusCode: Int
    let body: Data
    private(set) var lastRequest: URLRequest?

    init(statusCode: Int, body: Data) {
        self.statusCode = statusCode
        self.body = body
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        lastRequest = request
        let url = try #require(request.url)
        let response = try #require(
            HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: nil, headerFields: nil)
        )
        return (body, response)
    }
}

@Suite("MetaAPIClient")
struct MetaAPIClientTests {
    private let env = RhyviaEnvironment(
        name: "staging",
        webOrigin: "https://rhyvia-staging.vercel.app",
        supabaseURL: "",
        supabaseAnonKey: "",
        oauthCallbackScheme: "rhyvia-staging"
    )

    @Test("Decodes golden M0 meta.v1.json fixture and sends iOS headers")
    func decodesGoldenFixture() async throws {
        let fixtureURL = try #require(
            Bundle.module.url(forResource: "meta.v1", withExtension: "json", subdirectory: "Fixtures")
        )
        let fixtureData = try Data(contentsOf: fixtureURL)
        let mock = MockHTTPDataLoader(statusCode: 200, body: fixtureData)

        let client = MetaAPIClient(loader: mock, environment: env, appVersion: "0.1.0")
        let result = await client.fetchMeta()

        let captured = await mock.lastRequest
        #expect(captured?.value(forHTTPHeaderField: "X-Rhyvia-Platform") == "ios")
        #expect(captured?.value(forHTTPHeaderField: "X-Rhyvia-App-Version") == "0.1.0")

        let meta = try result.get()
        #expect(meta.apiVersion == 1)
        #expect(meta.canonicalDomain == "https://rhyvia.fishu.io.vn")
        #expect(meta.featureFlags.notificationsEnabled == true)
        #expect(meta.mapStyles.dark.contains("openfreemap.org"))
    }

    @Test("Maps HTTP 503 to retryable unavailable error")
    func maps503ToRetryableError() async {
        let mock = MockHTTPDataLoader(statusCode: 503, body: Data(#"{"error":"DOWN"}"#.utf8))
        let client = MetaAPIClient(loader: mock, environment: env, appVersion: "0.1.0")
        let result = await client.fetchMeta()

        switch result {
        case .success:
            Issue.record("Expected failure on HTTP 503")
        case .failure(let err):
            #expect(err.code == .unavailable)
            #expect(err.retryable == true)
        }
    }
}
