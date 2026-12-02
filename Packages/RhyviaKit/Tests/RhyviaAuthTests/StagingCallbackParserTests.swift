import Foundation
import Testing
@testable import RhyviaAuth

@Suite("Staging Vercel OAuth Callback Parsing (M7.9)")
struct StagingCallbackParserTests {
    @Test("AuthCallbackParser accepts staging Vercel HTTPS callback and rejects untrusted hosts")
    func stagingVercelCallbackParsing() throws {
        let stagingURL = try #require(
            URL(string: "https://rhyvia-staging.vercel.app/auth/callback?code=stg123&state=s1")
        )
        #expect(AuthCallbackParser.parse(stagingURL) == .authorizationCode(code: "stg123", state: "s1"))

        let untrustedURL = try #require(URL(string: "https://evil.example/auth/callback?code=steal"))
        #expect(AuthCallbackParser.parse(untrustedURL) == .ignored)
    }
}
