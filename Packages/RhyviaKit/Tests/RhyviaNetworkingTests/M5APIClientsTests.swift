import Foundation
import Testing
@testable import RhyviaCore
@testable import RhyviaNetworking

private struct M5NetworkGoldenFixture: Decodable {
    let accountDeleteErrorCases: [M5DeleteErrorCase]
}

private struct M5DeleteErrorCase: Decodable {
    let httpStatus: Int
    let errorCode: String
    let expectedCanonical: String
    let expectedRetryable: Bool
}

private actor M5ScriptedHTTPLoader: HTTPDataLoader {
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

@Suite("M5 Forum, Profile & Account Deletion API Clients")
struct M5APIClientsTests {
    private let env = RhyviaEnvironment(
        name: "staging",
        webOrigin: "https://rhyvia-staging.vercel.app",
        supabaseURL: "https://dfngybicrsbgbdwcefin.supabase.co",
        supabaseAnonKey: "test-anon-key",
        oauthCallbackScheme: "rhyvia"
    )

    private func makeForumLoader() -> M5ScriptedHTTPLoader {
        M5ScriptedHTTPLoader { req in
            let path = req.url?.path ?? ""
            if req.httpMethod == "GET" && path.hasSuffix("/rest/v1/forum_threads") {
                let json = """
                [{"id":"33333333-3333-4333-8333-333333333333",\
                "category_id":"00000000-0000-4000-8000-000000000001",\
                "title":"Hanoi cabinets","body":"Body text","is_pinned":false,\
                "is_locked":false,"is_hidden":false,"reply_count":2,\
                "last_activity_at":"2026-12-01T15:00:00Z","created_at":"2026-12-01T14:00:00Z","profiles":null}]
                """
                return (200, Data(json.utf8))
            }
            if req.httpMethod == "POST" && path.hasSuffix("/rest/v1/forum_threads") {
                let json = """
                [{"id":"33333333-3333-4333-8333-333333333333",\
                "category_id":"00000000-0000-4000-8000-000000000001",\
                "title":"Hanoi cabinets","body":"Sharing updates.","is_pinned":false,\
                "is_locked":false,"is_hidden":false,"reply_count":0,\
                "last_activity_at":"2026-12-01T15:00:00Z","created_at":"2026-12-01T15:00:00Z"}]
                """
                return (201, Data(json.utf8))
            }
            if req.httpMethod == "POST" && path.hasSuffix("/rest/v1/forum_posts") {
                let json = """
                [{"id":"55555555-5555-4555-8555-555555555555",\
                "thread_id":"33333333-3333-4333-8333-333333333333",\
                "body":"Thanks!","is_hidden":false,"created_at":"2026-12-01T15:01:00Z"}]
                """
                return (201, Data(json.utf8))
            }
            return (404, Data("{}".utf8))
        }
    }

    @Test("ForumAPIClient queries threads, maps deleted authors, and sends idempotent writes")
    func forumClientPayloads() async {
        let loader = makeForumLoader()
        let client = ForumAPIClient(loader: loader, environment: env, appVersion: "0.5.0")
        let listRes = await client.fetchThreads(
            query: ForumThreadQuery(searchQuery: "maimai*100%", sort: .mostDiscussed)
        )
        #expect((try? listRes.get().first?.author.displayLabel) == "Deleted User")

        let created = await client.createThread(
            accessToken: "jwt",
            authorID: "11111111-1111-4111-8111-111111111111",
            draft: ForumThreadDraft(
                categoryID: "00000000-0000-4000-8000-000000000001",
                title: "Hanoi cabinets",
                body: "Sharing updates.",
                clientRequestID: "22222222-2222-4222-8222-222222222222"
            )
        )
        #expect((try? created.get().title) == "Hanoi cabinets")

        let reply = await client.createReply(
            accessToken: "jwt",
            authorID: "11111111-1111-4111-8111-111111111111",
            draft: ForumReplyDraft(
                threadID: "33333333-3333-4333-8333-333333333333",
                body: "Thanks!",
                clientRequestID: "44444444-4444-4444-8444-444444444444"
            )
        )
        #expect((try? reply.get().body) == "Thanks!")
        #expect(await loader.requests().count == 3)
    }

    @Test("Profile update excludes privileged columns and account delete maps golden errors")
    func profileAndAccountDeleteParity() async throws {
        let loader = M5ScriptedHTTPLoader { req in
            if req.httpMethod == "PATCH" {
                let json = """
                [{"id":"11111111-1111-4111-8111-111111111111","username":"fishu_jp",\
                "display_name":"Fishu","bio":"Player","home_country":"JP","role":"user","is_banned":false}]
                """
                return (200, Data(json.utf8))
            }
            let json = #"{"deleted":true,"idempotent":false,"storageRemoved":{"venueMedia":1,"reportMedia":0}}"#
            return (200, Data(json.utf8))
        }
        let client = ProfileAndAccountAPIClient(loader: loader, environment: env, appVersion: "0.5.0")
        let updated = await client.updateMyProfile(
            accessToken: "jwt",
            userID: "11111111-1111-4111-8111-111111111111",
            draft: ProfileEditDraft(username: "fishu_jp", displayName: "Fishu", bio: "Player", homeCountry: "jp")
        )
        #expect((try? updated.get().homeCountry) == "JP")
        let patchBody = String(data: (await loader.requests()).first?.httpBody ?? Data(), encoding: .utf8) ?? ""
        #expect(!patchBody.contains("\"role\""))
        #expect(!patchBody.contains("\"is_banned\""))

        let deleted = await client.deleteAccount(accessToken: "jwt", confirmation: "DELETE")
        #expect((try? deleted.get().deleted) == true)

        let url = try #require(
            Bundle.module.url(
                forResource: "m5-markdown-and-forum-golden.v1",
                withExtension: "json",
                subdirectory: "Fixtures"
            )
        )
        let fixture = try JSONDecoder().decode(M5NetworkGoldenFixture.self, from: try Data(contentsOf: url))
        for item in fixture.accountDeleteErrorCases {
            let err = ProfileAndAccountAPIClient.mapAccountDeleteError(
                httpStatus: item.httpStatus,
                rawBody: #"{"error":"\#(item.errorCode)","message":"err"}"#
            )
            #expect(err.code.rawValue == item.expectedCanonical)
            #expect(err.retryable == item.expectedRetryable)
        }
    }
}
