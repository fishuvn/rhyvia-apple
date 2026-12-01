import Foundation
import Testing
import RhyviaCore
import RhyviaNetworking

private struct GoldenErrorsFixture: Decodable {
    struct ErrorCase: Decodable {
        let httpStatus: Int
        let pgCode: String?
        let message: String?
        let expectedCode: String
        let expectedRetryable: Bool
    }
    let supabaseErrors: [ErrorCase]
}

private actor ScriptedHTTPLoader: HTTPDataLoader {
    private var requests: [URLRequest] = []
    private let responder: @Sendable (URLRequest) -> (Int, Data)

    init(responder: @escaping @Sendable (URLRequest) -> (Int, Data)) {
        self.responder = responder
    }

    func capturedRequests() -> [URLRequest] {
        requests
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        requests.append(request)
        let (status, body) = responder(request)
        let url = try #require(request.url)
        let response = try #require(
            HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
        )
        return (body, response)
    }
}

@Suite("M4 Contribution & Notification API Clients")
struct M4APIClientsTests {
    private let env = RhyviaEnvironment(
        name: "staging",
        webOrigin: "https://rhyvia-staging.vercel.app",
        supabaseURL: "https://dfngybicrsbgbdwcefin.supabase.co",
        supabaseAnonKey: "test-anon-key",
        oauthCallbackScheme: "rhyvia-staging"
    )

    @Test("SupabaseErrorMapper matches every shared golden error case")
    func errorMapperGoldenParity() throws {
        let url = try #require(
            Bundle.module.url(
                forResource: "m4-deeplink-and-error-golden.v1",
                withExtension: "json",
                subdirectory: "Fixtures"
            )
        )
        let fixture = try JSONDecoder().decode(GoldenErrorsFixture.self, from: try Data(contentsOf: url))
        #expect(!fixture.supabaseErrors.isEmpty)

        for item in fixture.supabaseErrors {
            let mapped = SupabaseErrorMapper.mapStructured(
                httpStatus: item.httpStatus,
                pgCode: item.pgCode,
                rawMessage: item.message,
                fallbackLabel: "resource"
            )
            #expect(mapped.code.rawValue == item.expectedCode)
            #expect(mapped.retryable == item.expectedRetryable)
        }
    }

    private func makeContributionLoader() -> ScriptedHTTPLoader {
        ScriptedHTTPLoader { req in
            let path = req.url?.path ?? ""
            if path.hasSuffix("/rpc/confirm_cabinet_working") {
                return (200, Data("\"2026-12-01T15:00:00Z\"".utf8))
            }
            if path.hasSuffix("/rest/v1/problem_reports") {
                let json = """
                [{"id":"33333333-3333-4333-8333-333333333333","venue_id":"11111111-1111-4111-8111-111111111111",\
                "category":"hardware_issue","severity":"high","title":"Stuck key",\
                "description":"Key 2 sticks.","status":"open","created_at":"2026-12-01T15:00:00Z"}]
                """
                return (201, Data(json.utf8))
            }
            if path.hasSuffix("/rest/v1/venue_change_requests") {
                let json = """
                [{"id":"44444444-4444-4444-8444-444444444444","request_type":"update_venue",\
                "venue_id":"11111111-1111-4111-8111-111111111111","reason":"Updated hours",\
                "status":"pending","created_at":"2026-12-01T15:00:00Z"}]
                """
                return (201, Data(json.utf8))
            }
            return (404, Data("{}".utf8))
        }
    }

    @Test("ContributionAPIClient sends authenticated RPC and REST payloads")
    func contributionClientPayloads() async {
        let loader = makeContributionLoader()
        let client = ContributionAPIClient(loader: loader, environment: env, appVersion: "0.4.0")
        let cab = await client.confirmCabinetWorking(
            accessToken: "jwt-token",
            cabinetID: "22222222-2222-4222-8222-222222222222"
        )
        #expect((try? cab.get().confirmedAt) == "2026-12-01T15:00:00Z")

        let rep = await client.submitProblemReport(
            accessToken: "jwt-token",
            reporterID: "55555555-5555-4555-8555-555555555555",
            draft: ProblemReportDraft(
                venueID: "11111111-1111-4111-8111-111111111111",
                title: "Stuck key",
                description: "Key 2 sticks."
            )
        )
        #expect((try? rep.get().status) == .open)

        let chg = await client.submitVenueChangeRequest(
            accessToken: "jwt-token",
            submittedBy: "55555555-5555-4555-8555-555555555555",
            draft: VenueChangeRequestDraft(
                requestType: .updateVenue,
                venueID: "11111111-1111-4111-8111-111111111111",
                reason: "Updated hours",
                payload: VenueChangePayload(hoursText: "10:00-22:00")
            )
        )
        #expect((try? chg.get().status) == .pending)

        let captured = await loader.capturedRequests()
        #expect(captured.count == 3)
        for req in captured {
            #expect(req.value(forHTTPHeaderField: "apikey") == "test-anon-key")
            #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer jwt-token")
        }
    }

    @Test("NotificationAPIClient registers/unregisters APNs tokens and upserts preferences")
    func notificationClientPayloads() async {
        let loader = ScriptedHTTPLoader { req in
            let path = req.url?.path ?? ""
            if path.hasSuffix("/rpc/register_push_token") {
                return (200, Data("\"66666666-6666-4666-8666-666666666666\"".utf8))
            }
            if path.hasSuffix("/rest/v1/device_push_tokens") && req.httpMethod == "DELETE" {
                return (204, Data())
            }
            if path.hasSuffix("/rpc/mark_all_notifications_read") {
                return (200, Data("3".utf8))
            }
            if path.hasSuffix("/rest/v1/notification_preferences") {
                let json = """
                [{"user_id":"55555555-5555-4555-8555-555555555555","push_enabled":true,\
                "forum_replies":false,"forum_mentions":true,"venue_updates":true,"report_updates":true}]
                """
                return (200, Data(json.utf8))
            }
            return (403, Data("{\"code\":\"42501\",\"message\":\"FORBIDDEN\"}".utf8))
        }

        let client = NotificationAPIClient(loader: loader, environment: env, appVersion: "0.4.0")
        let tokenHex = String(repeating: "ab", count: 32)
        let reg = await client.registerPushToken(
            accessToken: "jwt-token",
            request: PushTokenRegistrationRequest(
                platform: .ios,
                provider: .apns,
                environment: .sandbox,
                token: tokenHex,
                deviceIDHash: PushTokenSecurity.sha256Hex("install-id"),
                appVersion: "0.4.0"
            )
        )
        #expect((try? reg.get()) == "66666666-6666-4666-8666-666666666666")

        let del = await client.unregisterPushToken(accessToken: "jwt-token", provider: .apns, token: tokenHex)
        #expect((try? del.get()) != nil)

        let marked = await client.markAllNotificationsRead(accessToken: "jwt-token")
        #expect((try? marked.get()) == 3)

        let saved = await client.upsertNotificationPreferences(
            accessToken: "jwt-token",
            preferences: NotificationPreferences(
                userID: "55555555-5555-4555-8555-555555555555",
                forumReplies: false
            )
        )
        #expect((try? saved.get().forumReplies) == false)
    }
}
