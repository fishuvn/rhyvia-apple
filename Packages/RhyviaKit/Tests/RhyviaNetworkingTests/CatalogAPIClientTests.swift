import Foundation
import Testing
import RhyviaCore
import RhyviaNetworking

private actor SequencedHTTPDataLoader: HTTPDataLoader {
    enum Step: Sendable {
        case response(statusCode: Int, body: Data)
        case throwCancelled
        case throwNetworkError
    }

    private var steps: [Step]
    private(set) var recordedRequests: [URLRequest] = []

    init(steps: [Step]) {
        self.steps = steps
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        recordedRequests.append(request)
        let step = steps.isEmpty ? .response(statusCode: 500, body: Data()) : steps.removeFirst()
        switch step {
        case .throwCancelled:
            throw CancellationError()
        case .throwNetworkError:
            throw URLError(.notConnectedToInternet)
        case .response(let statusCode, let body):
            let url = try #require(request.url)
            let response = try #require(
                HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: nil, headerFields: nil)
            )
            return (body, response)
        }
    }
}

@Suite("CatalogAPIClient")
struct CatalogAPIClientTests {
    private let env = RhyviaEnvironment(
        name: "staging",
        webOrigin: "https://rhyvia-staging.vercel.app",
        supabaseURL: "https://example.supabase.co",
        supabaseAnonKey: "public-anon-test-key",
        oauthCallbackScheme: "rhyvia-staging"
    )

    private func loadFixture(_ name: String) throws -> Data {
        let url = try #require(
            Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")
        )
        return try Data(contentsOf: url)
    }

    @Test("Decodes golden games fixture and sends public anon headers")
    func decodesGoldenGamesFixture() async throws {
        let data = try loadFixture("games.v1")
        let loader = SequencedHTTPDataLoader(steps: [.response(statusCode: 200, body: data)])
        let client = CatalogAPIClient(loader: loader, environment: env, appVersion: "0.2.0", retryDelayNanoseconds: 0)

        let result = try await client.fetchGames()
        let requests = await loader.recordedRequests
        #expect(requests.count == 1)
        #expect(requests[0].url?.path == "/rest/v1/games")
        #expect(requests[0].value(forHTTPHeaderField: "apikey") == "public-anon-test-key")

        let games = try result.get()
        #expect(games.count == 2)
        #expect(games[0].slug == "maimai-dx")
        #expect(games[1].shortName == "SDVX")
    }

    @Test("Decodes golden songs fixture with facets, missing optional fields, and query parameters")
    func decodesGoldenSongsFixture() async throws {
        let data = try loadFixture("songs.v1")
        let loader = SequencedHTTPDataLoader(steps: [.response(statusCode: 200, body: data)])
        let client = CatalogAPIClient(loader: loader, environment: env, appVersion: "0.2.0", retryDelayNanoseconds: 0)

        let result = try await client.searchSongs(
            SongSearchQuery(
                gameSlug: "maimai-dx",
                query: "Altale",
                difficulty: "master",
                minLevel: 12.0,
                maxLevel: 14.0,
                sort: .levelDesc,
                page: 1,
                limit: 24,
                includeFacets: true
            )
        )

        let requests = await loader.recordedRequests
        let urlString = requests.first?.url?.absoluteString ?? ""
        #expect(urlString.contains("game=maimai-dx"))
        #expect(urlString.contains("difficulty=MASTER"))
        #expect(urlString.contains("sort=level_desc"))
        #expect(urlString.contains("includeFacets=1"))

        let payload = try result.get()
        #expect(payload.songs.count == 2)
        #expect(payload.songs[0].charts.count == 2)
        #expect(payload.songs[1].bpmText == nil)
        #expect(payload.songs[1].charts[0].totalNotes == nil)
        #expect(payload.facets?.genres == ["GAME & VARIETY", "SDVX ORIGINAL"])
    }

    @Test("Retries once on transient 503 and succeeds on second attempt")
    func retriesTransient503() async throws {
        let data = try loadFixture("songs.v1")
        let loader = SequencedHTTPDataLoader(
            steps: [
                .response(statusCode: 503, body: Data(#"{"error":"unavailable"}"#.utf8)),
                .response(statusCode: 200, body: data),
            ]
        )
        let client = CatalogAPIClient(
            loader: loader,
            environment: env,
            appVersion: "0.2.0",
            maxReadRetries: 1,
            retryDelayNanoseconds: 0
        )

        let result = try await client.searchSongs(SongSearchQuery())
        let requests = await loader.recordedRequests
        #expect(requests.count == 2)
        #expect((try result.get()).songs.count == 2)
    }

    @Test("Does not retry HTTP 400 validation errors and maps malformed JSON cleanly")
    func mapsErrorsWithoutUnsafeRetry() async throws {
        let badReqLoader = SequencedHTTPDataLoader(
            steps: [.response(statusCode: 400, body: Data(#"{"error":"Invalid game filter slug."}"#.utf8))]
        )
        let badReqClient = CatalogAPIClient(
            loader: badReqLoader,
            environment: env,
            appVersion: "0.2.0",
            maxReadRetries: 2,
            retryDelayNanoseconds: 0
        )
        let badReqResult = try await badReqClient.searchSongs(SongSearchQuery())
        #expect(await badReqLoader.recordedRequests.count == 1)
        switch badReqResult {
        case .success:
            Issue.record("Expected validation error")
        case .failure(let err):
            #expect(err.code == .validationError)
            #expect(err.retryable == false)
        }

        let malformedLoader = SequencedHTTPDataLoader(
            steps: [.response(statusCode: 200, body: Data("{bad json".utf8))]
        )
        let malformedResult = try await CatalogAPIClient(
            loader: malformedLoader,
            environment: env,
            appVersion: "0.2.0",
            retryDelayNanoseconds: 0
        ).searchSongs(SongSearchQuery())
        switch malformedResult {
        case .success:
            Issue.record("Expected malformed decode failure")
        case .failure(let err):
            #expect(err.code == .unavailable)
            #expect(err.retryable == false)
        }
    }

    @Test("Handles empty responses and propagates CancellationError without swallowing")
    func handlesEmptyAndCancellation() async throws {
        let emptyJSON = Data(#"{"songs":[],"totalCount":0,"page":1,"limit":24,"totalPages":0,"configured":true}"#.utf8)
        let emptyLoader = SequencedHTTPDataLoader(steps: [.response(statusCode: 200, body: emptyJSON)])
        let emptyResult = try await CatalogAPIClient(
            loader: emptyLoader,
            environment: env,
            appVersion: "0.2.0",
            retryDelayNanoseconds: 0
        ).searchSongs(SongSearchQuery())
        #expect((try emptyResult.get()).songs.isEmpty)

        let cancelLoader = SequencedHTTPDataLoader(steps: [.throwCancelled])
        let cancelClient = CatalogAPIClient(
            loader: cancelLoader,
            environment: env,
            appVersion: "0.2.0",
            retryDelayNanoseconds: 0
        )
        var didCancel = false
        do {
            _ = try await cancelClient.searchSongs(SongSearchQuery())
        } catch is CancellationError {
            didCancel = true
        }
        #expect(didCancel == true)
    }

    @Test("Parses nested Next.js maintenance 503 error envelope cleanly")
    func parsesNestedMaintenance503Envelope() async throws {
        let body = Data(
            """
            {"error":{"code":"MAINTENANCE_MODE","message":"Catalog maintenance.","retryable":true},\
            "maintenance":{"active":true,"message":"Catalog maintenance."}}
            """.utf8
        )
        let loader = SequencedHTTPDataLoader(steps: [.response(statusCode: 503, body: body)])
        let client = CatalogAPIClient(
            loader: loader,
            environment: env,
            appVersion: "0.2.0",
            maxReadRetries: 0,
            retryDelayNanoseconds: 0
        )
        let result = try await client.searchSongs(SongSearchQuery())
        switch result {
        case .success:
            Issue.record("Expected maintenance failure")
        case .failure(let err):
            #expect(err.code == .unavailable)
            #expect(err.retryable == true)
            #expect(err.message == "Catalog maintenance.")
        }
    }
}
