import CryptoKit
import Foundation
import Testing
import RhyviaCore
@testable import RhyviaNetworking

private actor StubVenueHTTPLoader: HTTPDataLoader {
    private var handler: @Sendable (URLRequest) async throws -> (Data, URLResponse)
    private(set) var recordedRequests: [URLRequest] = []

    init(handler: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse)) {
        self.handler = handler
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        recordedRequests.append(request)
        return try await handler(request)
    }
}

@Suite("VenueAPIClient")
struct VenueAPIClientTests {
    private let environment = RhyviaEnvironment(
        name: "test",
        webOrigin: "https://rhyvia.fishu.io.vn",
        supabaseURL: "https://example.supabase.co",
        supabaseAnonKey: "anon-key",
        oauthCallbackScheme: "rhyvia"
    )

    private let expectedChecksums: [String: String] = [
        "venues-bounds.v1": "ac932a16c41ae8a2305ed4ae73bd765f91cb2d200d6ea974820bf7551989a2f6",
        "venue-detail.v1": "96ee0d8ff6646f4ecd7bbd3649566857d4396b1915578bccaf108560505875a5",
    ]

    private func loadFixture(_ name: String) throws -> Data {
        let url = try #require(
            Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")
        )
        let data = try Data(contentsOf: url)
        if let expected = expectedChecksums[name] {
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            #expect(digest == expected)
        }
        return data
    }

    @Test("Decodes shared venues-bounds.v1.json fixture and forwards filter query params")
    func decodesBoundsFixtureAndQueryParams() async throws {
        let fixtureData = try loadFixture("venues-bounds.v1")
        let loader = StubVenueHTTPLoader { request in
            let url = try #require(request.url)
            let response = try #require(
                HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Cache-Control": "public, s-maxage=30, stale-while-revalidate=120"]
                )
            )
            return (fixtureData, response)
        }
        let client = VenueAPIClient(loader: loader, environment: environment, appVersion: "0.3.0")
        let query = VenueBoundsQuery(
            bounds: ViewportBounds(minLat: 35.6, minLng: 139.6, maxLat: 35.7, maxLng: 139.8),
            gameSlugs: ["maimai-dx", "chunithm"],
            verifiedOnly: true,
            workingOnly: true,
            minCabinets: 2,
            statusFilter: .activeOnly,
            keyword: "Shibuya"
        )

        let result = try await client.fetchVenuesInBounds(query)
        let response = try result.get()
        #expect(response.cacheMaxAgeSeconds == 30)
        #expect(response.payload.configured == true)
        #expect(response.payload.venues.count == 2)
        #expect(response.payload.venues[0].slug == "round1-shibuya")
        #expect(response.payload.venues[0].totalCabinetCount == 12)
        #expect(response.payload.venues[0].inventoryStatus == .confirmed)
        #expect(response.payload.venues[1].inventoryStatus == .unknown)
        #expect(response.payload.venues[1].verifiedAt == nil)

        let recorded = await loader.recordedRequests
        let urlString = try #require(recorded.first?.url?.absoluteString)
        #expect(urlString.contains("games=maimai-dx,chunithm"))
        #expect(urlString.contains("verifiedOnly=true"))
        #expect(urlString.contains("workingOnly=true"))
        #expect(urlString.contains("minCabinets=2"))
        #expect(urlString.contains("status=active"))
        #expect(urlString.contains("q=Shibuya"))
    }

    @Test("Decodes shared venue-detail.v1.json fixture with separate freshness and cabinet working flags")
    func decodesVenueDetailFixture() async throws {
        let fixtureData = try loadFixture("venue-detail.v1")
        let loader = StubVenueHTTPLoader { request in
            let url = try #require(request.url)
            let response = try #require(
                HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Cache-Control": "public, s-maxage=60"]
                )
            )
            return (fixtureData, response)
        }
        let client = VenueAPIClient(loader: loader, environment: environment, appVersion: "0.3.0")

        let response = try await client.fetchVenueDetail(slug: " GiGO-Shibuya ").get()
        #expect(response.cacheMaxAgeSeconds == 60)
        #expect(response.payload.venue.slug == "gigo-shibuya")
        #expect(response.payload.venue.totalCabinetCount == 2)
        #expect(response.payload.venue.workingCabinetCount == 1)
        #expect(response.payload.venue.verifiedAt == "2026-10-12T08:00:00Z")
        #expect(response.payload.venue.lastInventoryConfirmedAt == "2026-11-29T18:45:00Z")
        #expect(response.payload.cabinets.count == 2)
        #expect(response.payload.cabinets[0].isWorking == true)
        #expect(response.payload.cabinets[1].isWorking == false)
        #expect(response.payload.cabinets[1].hasHighSeverityReport == true)
    }

    @Test("Surfaces 429 Retry-After without blind retries and rejects invalid slugs client-side")
    func handlesRateLimitAndInvalidSlugs() async throws {
        let loader = StubVenueHTTPLoader { request in
            let url = try #require(request.url)
            let response = try #require(
                HTTPURLResponse(
                    url: url,
                    statusCode: 429,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Retry-After": "42"]
                )
            )
            let body = Data(#"{"error":"Too many venue requests"}"#.utf8)
            return (body, response)
        }
        let client = VenueAPIClient(loader: loader, environment: environment, appVersion: "0.3.0")

        let invalidSlugResult = try await client.fetchVenueDetail(slug: "../admin")
        if case .failure(let error) = invalidSlugResult {
            #expect(error.code == .validationError)
        } else {
            Issue.record("Expected validationError for invalid slug")
        }
        #expect(await loader.recordedRequests.isEmpty)

        let rateLimitResult = try await client.fetchVenuesInBounds(
            VenueBoundsQuery(bounds: ViewportBounds(minLat: 35.0, minLng: 139.0, maxLat: 36.0, maxLng: 140.0))
        )
        if case .failure(let error) = rateLimitResult {
            #expect(error.code == .rateLimited)
            #expect(error.retryAfterSeconds == 42)
        } else {
            Issue.record("Expected rateLimited error")
        }
        #expect(await loader.recordedRequests.count == 1)
    }

    @Test("Maps 404 and 503 responses to canonical AppError codes")
    func mapsNotFoundAndUnavailableErrors() async throws {
        let loader404 = StubVenueHTTPLoader { request in
            let url = try #require(request.url)
            let response = try #require(
                HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)
            )
            return (Data(#"{"error":"Venue not found"}"#.utf8), response)
        }
        let client404 = VenueAPIClient(loader: loader404, environment: environment, appVersion: "0.3.0")
        let notFound = try await client404.fetchVenueDetail(slug: "missing-arcade")
        if case .failure(let error) = notFound {
            #expect(error.code == .notFound)
            #expect(!error.retryable)
        } else {
            Issue.record("Expected notFound")
        }

        let loader503 = StubVenueHTTPLoader { request in
            let url = try #require(request.url)
            let response = try #require(
                HTTPURLResponse(url: url, statusCode: 503, httpVersion: "HTTP/1.1", headerFields: nil)
            )
            return (Data(#"{"error":"Backend unconfigured"}"#.utf8), response)
        }
        let client503 = VenueAPIClient(loader: loader503, environment: environment, appVersion: "0.3.0")
        let unavailable = try await client503.fetchVenueDetail(slug: "round1-shibuya")
        if case .failure(let error) = unavailable {
            #expect(error.code == .unavailable)
            #expect(error.retryable)
        } else {
            Issue.record("Expected unavailable")
        }
    }

    @Test("Decodes production cashless payment and minor_issue condition with unknown fallback")
    func decodesProductionCabinetEnumsAndUnknownFallback() throws {
        let json = """
        {
          "id": "10000000-0000-4000-8000-000000000099",
          "label": "CHUNITHM #1",
          "version_edition": "VERSE",
          "payment_type": "cashless",
          "price_amount": 100,
          "price_currency": "JPY",
          "condition": "minor_issue",
          "condition_note": "Slider edge slightly worn",
          "last_confirmed_at": "2026-12-09T07:00:00Z",
          "open_reports_count": 1,
          "has_high_severity_report": false,
          "is_working": true,
          "game": null
        }
        """
        let decoded = try JSONDecoder().decode(PublicVenueCabinet.self, from: Data(json.utf8))
        #expect(decoded.paymentType == .cashless)
        #expect(decoded.condition == .minorIssue)

        let futureJSON = """
        {
          "id": "10000000-0000-4000-8000-000000000100",
          "label": "Future Cab",
          "payment_type": "nfc_pass",
          "condition": "calibrating",
          "open_reports_count": 0,
          "has_high_severity_report": false,
          "is_working": true
        }
        """
        let futureDecoded = try JSONDecoder().decode(PublicVenueCabinet.self, from: Data(futureJSON.utf8))
        #expect(futureDecoded.paymentType == .unknown)
        #expect(futureDecoded.condition == .unknown)
    }

    @Test("Parses nested Next.js maintenance 503 error envelope cleanly")
    func parsesNestedMaintenance503Envelope() async throws {
        let body = Data(
            """
            {"error":{"code":"MAINTENANCE_MODE","message":"Scheduled maintenance.","retryable":true},\
            "maintenance":{"active":true,"message":"Scheduled maintenance."}}
            """.utf8
        )
        let loader = StubVenueHTTPLoader { request in
            let url = try #require(request.url)
            let response = try #require(
                HTTPURLResponse(url: url, statusCode: 503, httpVersion: "HTTP/1.1", headerFields: nil)
            )
            return (body, response)
        }
        let client = VenueAPIClient(loader: loader, environment: environment, appVersion: "0.3.0")
        let result = try await client.fetchVenueDetail(slug: "gigo-shibuya")
        if case .failure(let error) = result {
            #expect(error.code == .unavailable)
            #expect(error.retryable)
            #expect(error.message == "Scheduled maintenance.")
        } else {
            Issue.record("Expected maintenance failure")
        }
    }
}
