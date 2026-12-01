import Foundation
import Testing
@testable import RhyviaCore
@testable import RhyviaNetworking

private struct M6NetworkGoldenFixture: Decodable {
    let errorMappingCases: [M6ErrorMappingCase]
}

private struct M6ErrorMappingCase: Decodable {
    let name: String
    let httpStatus: Int
    let pgCode: String?
    let rawMessage: String
    let expectedCanonical: String
    let expectedRetryable: Bool
}

private actor M6ScriptedHTTPLoader: HTTPDataLoader {
    private let handler: @Sendable (URLRequest, Int) -> (Int, Data)
    private var callIndex = 0

    init(handler: @escaping @Sendable (URLRequest, Int) -> (Int, Data)) {
        self.handler = handler
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        callIndex += 1
        let (status, payload) = handler(request, callIndex)
        guard let url = request.url ?? URL(string: "https://example.invalid"),
              let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else {
            throw URLError(.badURL)
        }
        return (payload, response)
    }
}

@Suite("M6 Moderation API Client & Golden Error Mapping")
struct M6ModerationAPIClientTests {
    private let env = RhyviaEnvironment(
        name: "staging",
        webOrigin: "https://rhyvia-staging.vercel.app",
        supabaseURL: "https://dfngybicrsbgbdwcefin.supabase.co",
        supabaseAnonKey: "test-anon-key",
        oauthCallbackScheme: "rhyvia"
    )

    @Test("SupabaseErrorMapper matches every M6 golden moderation and safety error vector")
    func goldenErrorMappingParity() throws {
        let url = try #require(
            Bundle.module.url(
                forResource: "m6-moderation-and-safety-golden.v1",
                withExtension: "json",
                subdirectory: "Fixtures"
            )
        )
        let fixture = try JSONDecoder().decode(M6NetworkGoldenFixture.self, from: try Data(contentsOf: url))
        #expect(!fixture.errorMappingCases.isEmpty)
        for item in fixture.errorMappingCases {
            let mapped = SupabaseErrorMapper.mapStructured(
                httpStatus: item.httpStatus,
                pgCode: item.pgCode,
                rawMessage: item.rawMessage,
                fallbackLabel: "moderation"
            )
            #expect(mapped.code.rawValue == item.expectedCanonical)
            #expect(mapped.retryable == item.expectedRetryable)
        }
    }

    @Test("Abuse report submission handles success and 23505 duplicate open report")
    func submitAbuseReportAndDuplicate() async {
        let loader = M6ScriptedHTTPLoader { _, idx in
            if idx == 1 {
                return (201, Data(#"[{"id":"99999999-9999-4999-8999-999999999999"}]"#.utf8))
            }
            return (409, Data(#"{"code":"23505","message":"duplicate key idx_content_flags_unique_open"}"#.utf8))
        }
        let client = ModerationAPIClient(loader: loader, environment: env, appVersion: "0.6.0")
        let draft = AbuseReportDraft(
            targetType: .thread,
            targetID: "22222222-2222-4222-8222-222222222222",
            reasonCategory: .spam,
            detail: "Spam link"
        )
        let first = await client.submitAbuseReport(
            accessToken: "jwt",
            reporterID: "11111111-1111-4111-8111-111111111111",
            draft: draft
        )
        #expect((try? first.get().flagID) == "99999999-9999-4999-8999-999999999999")

        let second = await client.submitAbuseReport(
            accessToken: "jwt",
            reporterID: "11111111-1111-4111-8111-111111111111",
            draft: draft
        )
        if case .failure(let err) = second {
            #expect(err.code == .conflict)
        } else {
            Issue.record("Expected conflict error on duplicate open abuse report")
        }
    }

    private func makeModerationLoader() -> M6ScriptedHTTPLoader {
        M6ScriptedHTTPLoader { req, idx in
            let path = req.url?.path ?? ""
            if path.hasSuffix("/rpc/approve_venue_change_request") && idx == 1 {
                return (400, Data(#"{"code":"P0001","message":"STALE_REVISION"}"#.utf8))
            }
            if path.hasSuffix("/rpc/approve_venue_change_request") {
                return (200, Data(#""aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa""#.utf8))
            }
            if path.hasSuffix("/rest/v1/forum_threads") {
                let json = #"[{"id":"22222222-2222-4222-8222-222222222222","#
                    + #""is_pinned":true,"is_locked":true,"is_hidden":false}]"#
                return (200, Data(json.utf8))
            }
            if path.hasSuffix("/rest/v1/forum_posts") {
                return (200, Data(#"[{"id":"33333333-3333-4333-8333-333333333333","is_hidden":true}]"#.utf8))
            }
            if path.hasSuffix("/rest/v1/venue_revisions") {
                let json = #"[{"id":"44444444-4444-4444-8444-444444444444","action":"updated","#
                    + #""summary":"Verified","created_at":"2026-12-01T15:00:00Z","approver":{"username":"mod"}}]"#
                return (200, Data(json.utf8))
            }
            if path.hasSuffix("/rest/v1/content_flags") {
                let json = #"[{"id":"55555555-5555-4555-8555-555555555555","target_type":"post","status":"resolved","#
                    + #""resolved_at":"2026-12-01T16:00:00Z","created_at":"2026-12-01T14:00:00Z","#
                    + #""resolver":{"username":"mod"}}]"#
                return (200, Data(json.utf8))
            }
            return (200, Data("[]".utf8))
        }
    }

    @Test("Moderation RPCs, forum patches, and audit history match backend contracts")
    func moderationRPCsAndAudit() async {
        let client = ModerationAPIClient(loader: makeModerationLoader(), environment: env, appVersion: "0.6.0")
        let reqID = "11111111-1111-4111-8111-111111111111"

        let stale = await client.approveVenueRequest(accessToken: "jwt", requestID: reqID)
        if case .failure(let err) = stale {
            #expect(ModerationTransitionValidator.isStaleRevisionConflict(err))
        } else {
            Issue.record("Expected stale revision conflict")
        }
        let forced = await client.approveVenueRequest(accessToken: "jwt", requestID: reqID, forceApply: true)
        #expect((try? forced.get()) == "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa")

        let threadRes = await client.moderateForumThread(
            accessToken: "jwt",
            threadID: "22222222-2222-4222-8222-222222222222",
            patch: ForumThreadModerationPatch(isPinned: true, isLocked: true)
        )
        #expect((try? threadRes.get().isLocked) == true)

        let postRes = await client.moderateForumPost(
            accessToken: "jwt",
            postID: "33333333-3333-4333-8333-333333333333",
            isHidden: true
        )
        #expect((try? postRes.get().isHidden) == true)

        let audit = await client.fetchModerationAuditHistory(accessToken: "jwt")
        #expect((try? audit.get().count) == 2)
    }
}
