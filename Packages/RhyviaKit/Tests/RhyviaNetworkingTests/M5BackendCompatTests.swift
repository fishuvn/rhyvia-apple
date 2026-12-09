import Foundation
import Testing
@testable import RhyviaCore
@testable import RhyviaNetworking

private struct AccountDeleteErrorCase {
    let status: Int
    let body: String
    let expectedCode: CanonicalErrorCode
    let expectedRetryable: Bool
}

private actor CompatScriptedHTTPLoader: HTTPDataLoader {
    private let handler: @Sendable (URLRequest) -> (Int, Data)
    private var captured: [URLRequest] = []

    init(handler: @escaping @Sendable (URLRequest) -> (Int, Data)) {
        self.handler = handler
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        captured.append(request)
        let (status, data) = handler(request)
        guard let url = request.url ?? URL(string: "https://example.invalid"),
              let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else {
            throw URLError(.badURL)
        }
        return (data, response)
    }

    func requests() -> [URLRequest] { captured }
}

@Suite("M5 Backend Contract Compatibility")
struct M5BackendCompatTests {
    private let env = RhyviaEnvironment(
        name: "staging",
        webOrigin: "https://rhyvia-staging.vercel.app",
        supabaseURL: "https://dfngybicrsbgbdwcefin.supabase.co",
        supabaseAnonKey: "test-anon-key",
        oauthCallbackScheme: "rhyvia"
    )

    @Test("ForumAPIClient hydrates authors via get_public_profiles RPC without profiles join")
    func forumHydratesPublicProfilesViaRPC() async throws {
        let authorA = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
        let authorDeleted = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
        let loader = CompatScriptedHTTPLoader { req in
            let path = req.url?.path ?? ""
            if req.httpMethod == "GET" && path.hasSuffix("/rest/v1/forum_threads") {
                let json = """
                [{"id":"33333333-3333-4333-8333-333333333333",\
                "category_id":"00000000-0000-4000-8000-000000000001",\
                "author_id":"\(authorA)","title":"Active thread","body":"Body",\
                "is_pinned":false,"is_locked":false,"is_hidden":false,"reply_count":1,\
                "last_activity_at":"2026-12-09T10:00:00Z","created_at":"2026-12-09T09:00:00Z"},\
                {"id":"44444444-4444-4444-8444-444444444444",\
                "category_id":"00000000-0000-4000-8000-000000000001",\
                "author_id":"\(authorDeleted)","title":"Old thread","body":"Body",\
                "is_pinned":false,"is_locked":false,"is_hidden":false,"reply_count":0,\
                "last_activity_at":"2026-12-09T08:00:00Z","created_at":"2026-12-09T08:00:00Z"}]
                """
                return (200, Data(json.utf8))
            }
            if req.httpMethod == "POST" && path.hasSuffix("/rest/v1/rpc/get_public_profiles") {
                let json = #"[{"id":"\#(authorA)","username":"riko_jp","display_name":"Riko","avatar_url":null}]"#
                return (200, Data(json.utf8))
            }
            return (404, Data("[]".utf8))
        }
        let client = ForumAPIClient(loader: loader, environment: env, appVersion: "0.5.0")
        let threads = try await client.fetchThreads(query: ForumThreadQuery()).get()
        #expect(threads.count == 2)
        #expect(threads[0].author.username == "riko_jp")
        #expect(threads[0].author.displayLabel == "Riko")
        #expect(threads[1].author.displayLabel == "Deleted User")

        let requests = await loader.requests()
        let threadsQuery = requests.first?.url?.query ?? ""
        #expect(!threadsQuery.contains("profiles!"))
        let rpcBody = String(data: requests.last?.httpBody ?? Data(), encoding: .utf8) ?? ""
        #expect(rpcBody.contains("p_user_ids"))
        #expect(rpcBody.contains(authorA))
        #expect(rpcBody.contains(authorDeleted))
    }

    @Test("ForumAPIClient falls back safely when get_public_profiles RPC fails on write")
    func forumWriteFallsBackOnProfileRPCFailure() async throws {
        let authorA = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
        let loader = CompatScriptedHTTPLoader { req in
            let path = req.url?.path ?? ""
            if req.httpMethod == "POST" && path.hasSuffix("/rest/v1/forum_threads") {
                let json = """
                [{"id":"33333333-3333-4333-8333-333333333333",\
                "category_id":"00000000-0000-4000-8000-000000000001",\
                "author_id":"\(authorA)","title":"New thread","body":"Body text",\
                "is_pinned":false,"is_locked":false,"is_hidden":false,"reply_count":0,\
                "last_activity_at":"2026-12-09T10:00:00Z","created_at":"2026-12-09T09:00:00Z"}]
                """
                return (201, Data(json.utf8))
            }
            return (503, Data(#"{"message":"temporary failure"}"#.utf8))
        }
        let client = ForumAPIClient(loader: loader, environment: env, appVersion: "0.5.0")
        let created = try await client.createThread(
            accessToken: "jwt",
            authorID: authorA,
            draft: ForumThreadDraft(
                categoryID: "00000000-0000-4000-8000-000000000001",
                title: "New thread",
                body: "Body text",
                clientRequestID: "22222222-2222-4222-8222-222222222222"
            )
        ).get()
        #expect(created.author.displayLabel == "Community Member")
    }

    @Test("Profile update serializes explicit JSON nulls when optional fields are cleared")
    func profileUpdateSerializesExplicitNulls() async throws {
        let loader = CompatScriptedHTTPLoader { _ in
            let json = """
            [{"id":"11111111-1111-4111-8111-111111111111","username":"fishu_jp",\
            "display_name":null,"bio":null,"home_country":null,"role":"user","is_banned":false}]
            """
            return (200, Data(json.utf8))
        }
        let client = ProfileAndAccountAPIClient(loader: loader, environment: env, appVersion: "0.5.0")
        let updated = await client.updateMyProfile(
            accessToken: "jwt",
            userID: "11111111-1111-4111-8111-111111111111",
            draft: ProfileEditDraft(username: "fishu_jp", displayName: "", bio: "", homeCountry: "")
        )
        let profile = try updated.get()
        #expect(profile.displayName == nil)
        let patchBody = String(data: (await loader.requests()).first?.httpBody ?? Data(), encoding: .utf8) ?? ""
        #expect(patchBody.contains("\"display_name\":null"))
        #expect(patchBody.contains("\"bio\":null"))
        #expect(patchBody.contains("\"home_country\":null"))
        #expect(!patchBody.contains("\"role\""))
        #expect(!patchBody.contains("\"is_banned\""))
    }

    @Test("Account delete rejects unverified 2xx payloads")
    func accountDeleteRejectsUnverifiedSuccess() async {
        for rawBody in [#"{"deleted":false}"#, "{}", "not-json"] {
            let loader = CompatScriptedHTTPLoader { _ in (200, Data(rawBody.utf8)) }
            let client = ProfileAndAccountAPIClient(loader: loader, environment: env, appVersion: "0.5.0")
            let result = await client.deleteAccount(accessToken: "jwt", confirmation: "DELETE")
            if case .failure(let err) = result {
                #expect(err.code == .unavailable)
                #expect(err.retryable == true)
            } else {
                Issue.record("Expected failure for unverified account delete payload: \(rawBody)")
            }
        }
    }

    @Test("Account delete maps PR 17 conflict and staging guard errors")
    func accountDeleteMapsPR17Errors() {
        let cases: [AccountDeleteErrorCase] = [
            AccountDeleteErrorCase(
                status: 409,
                body: #"{"error":"ACCOUNT_DELETION_IN_PROGRESS","message":"Deletion active","retryable":true}"#,
                expectedCode: .conflict,
                expectedRetryable: true
            ),
            AccountDeleteErrorCase(
                status: 409,
                body: #"{"error":"ACCOUNT_DELETION_CONFLICT","message":"Retry delete","retryable":true}"#,
                expectedCode: .conflict,
                expectedRetryable: true
            ),
            AccountDeleteErrorCase(
                status: 403,
                body: #"{"error":"STAGING_ACCOUNT_ACTION_BLOCKED","message":"Staging blocked","retryable":false}"#,
                expectedCode: .forbidden,
                expectedRetryable: false
            ),
            AccountDeleteErrorCase(
                status: 500,
                body: #"{"error":"UNCONFIGURED","message":"Missing service key"}"#,
                expectedCode: .unavailable,
                expectedRetryable: false
            ),
            AccountDeleteErrorCase(
                status: 500,
                body: #"{"error":"INTERNAL_ERROR","message":"Temporary error","retryable":true}"#,
                expectedCode: .unavailable,
                expectedRetryable: true
            ),
        ]

        for item in cases {
            let err = ProfileAndAccountAPIClient.mapAccountDeleteError(httpStatus: item.status, rawBody: item.body)
            #expect(err.code == item.expectedCode)
            #expect(err.retryable == item.expectedRetryable)
        }
    }
}
