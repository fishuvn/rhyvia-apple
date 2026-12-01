import Foundation
import Testing
import RhyviaAuth

private actor FakeTokenStore: AuthTokenStore {
    var session: StoredAuthSession?
    var pendingPKCE: (String, String)?
    var cleared = false

    func readSession() async -> StoredAuthSession? { session }
    func writeSession(_ session: StoredAuthSession) async throws { self.session = session }
    func savePendingPKCE(state: String, codeVerifier: String) async throws {
        pendingPKCE = (state, codeVerifier)
    }

    func consumePendingPKCE(state: String) async -> String? {
        defer { pendingPKCE = nil }
        guard let pending = pendingPKCE, pending.0 == state else { return nil }
        return pending.1
    }

    func clearAll() async {
        session = nil
        pendingPKCE = nil
        cleared = true
    }
}

private struct FakeRefresher: AuthTokenRefresher {
    let nextSession: StoredAuthSession?
    func refresh(refreshToken: String) async throws -> StoredAuthSession? { nextSession }
}

private actor FakeCacheWiper: AccountCacheWiper {
    private(set) var wiped = false
    func wipeAccountScopedCaches() async { wiped = true }
}

@Suite("PKCE & AuthSessionCoordinator")
struct PKCEAndAuthCoordinatorTests {
    @Test("Generates RFC 7636 S256 PKCE verifier and challenge")
    func generatesPKCE() {
        let pair = PKCEHelper.generate()
        #expect(pair.codeVerifier.count >= 43)
        #expect(!pair.codeVerifier.contains("="))
        #expect(pair.codeChallenge == PKCEHelper.sha256Base64URL(pair.codeVerifier))
    }

    @Test("Accepts trusted rhyvia.app and custom scheme callbacks and rejects untrusted hosts")
    func parsesCallbacksSecurely() throws {
        let prodURL = try #require(URL(string: "https://rhyvia.app/auth/callback?code=c1&state=s1"))
        #expect(AuthCallbackParser.parse(prodURL) == .authorizationCode(code: "c1", state: "s1"))

        let customURL = try #require(URL(string: "rhyvia://auth/callback?code=c2"))
        #expect(AuthCallbackParser.parse(customURL) == .authorizationCode(code: "c2", state: nil))

        let resetURL = try #require(URL(string: "https://rhyvia.app/auth/reset-password?code=rec1"))
        #expect(AuthCallbackParser.parse(resetURL) == .passwordRecovery(code: "rec1"))

        let evilURL = try #require(URL(string: "https://evil.example/auth/callback?code=steal"))
        #expect(AuthCallbackParser.parse(evilURL) == .ignored)

        let cleartextURL = try #require(URL(string: "http://rhyvia.app/auth/callback?code=nohttps"))
        #expect(AuthCallbackParser.parse(cleartextURL) == .ignored)
    }

    @Test("Restores guest mode, refreshes expired tokens, and wipes tokens + caches on sign out")
    @MainActor
    func managesSessionLifecycle() async throws {
        let store = FakeTokenStore()
        let wiper = FakeCacheWiper()
        let fresh = StoredAuthSession(
            userID: "u1",
            accessToken: "fresh-jwt",
            refreshToken: "fresh-rt",
            expiresAtEpochSec: 5_000
        )
        let coordinator = AuthSessionCoordinator(
            tokenStore: store,
            refresher: FakeRefresher(nextSession: fresh),
            cacheWiper: wiper,
            clock: { 1_000 }
        )

        await coordinator.restoreSession()
        #expect(coordinator.state == .guest)

        try await store.writeSession(
            StoredAuthSession(userID: "u1", accessToken: "old", refreshToken: "rt", expiresAtEpochSec: 900)
        )
        await coordinator.restoreSession()
        #expect(coordinator.state == .authenticated(fresh))

        await coordinator.signOutLocally()
        #expect(coordinator.state == .guest)
        #expect(await store.cleared == true)
        #expect(await wiper.wiped == true)
    }
}
