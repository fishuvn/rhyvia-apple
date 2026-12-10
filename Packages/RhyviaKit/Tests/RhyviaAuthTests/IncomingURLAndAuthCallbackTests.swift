import Foundation
import Testing
import RhyviaAuth
import RhyviaCore
import RhyviaNetworking

private actor MemoryTokenStore: AuthTokenStore {
    var session: StoredAuthSession?
    var pendingPKCE: (String, String)?
    var clearCount = 0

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
        clearCount += 1
    }
}

private actor StubCodeExchanger: AuthTokenRefresher, AuthCodeExchanging {
    var receivedCode: String?
    var receivedVerifier: String?
    var sessionToReturn: StoredAuthSession?

    init(sessionToReturn: StoredAuthSession?) {
        self.sessionToReturn = sessionToReturn
    }

    func refresh(refreshToken: String) async throws -> StoredAuthSession? {
        sessionToReturn
    }

    func exchangeCode(code: String, codeVerifier: String?) async throws -> StoredAuthSession? {
        receivedCode = code
        receivedVerifier = codeVerifier
        return sessionToReturn
    }
}

private actor TrackingCacheWiper: AccountCacheWiper {
    private(set) var wipeCount = 0
    func wipeAccountScopedCaches() async { wipeCount += 1 }
}

private struct MockAuthHTTPLoader: HTTPDataLoader {
    let statusCode: Int
    let responseBody: Data

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        guard let url = request.url else {
            throw URLError(.badURL)
        }
        let response = HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )
        return (responseBody, response ?? URLResponse())
    }
}

@Suite("IncomingURLRouter & AuthSessionCoordinator Callback Handling (Gate E1)")
struct IncomingURLAndAuthCallbackTests {
    @Test("IncomingURLRouter routes OAuth callbacks, Universal Links, and rejects untrusted URLs")
    func incomingURLRouting() throws {
        let oauthCustom = try #require(URL(string: "rhyvia://auth/callback?code=c1&state=st1"))
        #expect(IncomingURLRouter.route(oauthCustom) == .authCallback(.authorizationCode(code: "c1", state: "st1")))

        let oauthStaging = try #require(URL(string: "rhyvia-staging://auth/callback?code=c2&state=st2"))
        #expect(IncomingURLRouter.route(oauthStaging) == .authCallback(.authorizationCode(code: "c2", state: "st2")))

        let oauthDev = try #require(URL(string: "rhyvia-dev://auth/callback?error=access_denied"))
        #expect(IncomingURLRouter.route(oauthDev) == .authCallback(.error(code: "access_denied", description: nil)))

        let oauthHTTPS = try #require(URL(string: "https://rhyvia-staging.vercel.app/auth/callback?code=c3"))
        #expect(IncomingURLRouter.route(oauthHTTPS) == .authCallback(.authorizationCode(code: "c3", state: nil)))

        let venueLink = try #require(URL(string: "https://rhyvia.fishu.io.vn/venues/round1-shibuya"))
        #expect(IncomingURLRouter.route(venueLink) == .deepLink(.venueDetail(slug: "round1-shibuya")))

        let stagingSongs = try #require(URL(string: "https://rhyvia-staging.vercel.app/songs"))
        #expect(IncomingURLRouter.route(stagingSongs) == .deepLink(.songs))

        let threadID = "11111111-1111-4111-8111-111111111111"
        let forumLink = try #require(URL(string: "https://rhyvia.fishu.io.vn/forum/\(threadID)"))
        #expect(IncomingURLRouter.route(forumLink) == .deepLink(.forumThread(threadID: threadID, postID: nil)))

        let profileLink = try #require(URL(string: "https://rhyvia.fishu.io.vn/profile"))
        #expect(IncomingURLRouter.route(profileLink) == .deepLink(.profile(tab: nil)))

        let external = try #require(URL(string: "https://evil.example/venues/round1-shibuya"))
        #expect(IncomingURLRouter.route(external) == .ignored)

        let insecure = try #require(URL(string: "http://rhyvia.fishu.io.vn/songs"))
        #expect(IncomingURLRouter.route(insecure) == .ignored)
    }

    @Test("AuthSessionCoordinator exchanges PKCE OAuth callbacks and updates currentSession")
    @MainActor
    func pkceCallbackEstablishesSession() async throws {
        let expected = StoredAuthSession(
            userID: "11111111-1111-4111-8111-111111111111",
            accessToken: "jwt-oauth",
            refreshToken: "rt-oauth",
            expiresAtEpochSec: 2_000_000_000,
            email: "player@rhyvia.app"
        )
        let store = MemoryTokenStore()
        let exchanger = StubCodeExchanger(sessionToReturn: expected)
        let wiper = TrackingCacheWiper()
        let coordinator = AuthSessionCoordinator(
            tokenStore: store,
            refresher: exchanger,
            cacheWiper: wiper,
            codeExchanger: exchanger
        )

        let pkce = try await coordinator.beginPKCEFlow()
        let callbackURL = try #require(URL(string: "rhyvia://auth/callback?code=authcode99&state=\(pkce.state)"))
        let outcome = await coordinator.handleIncomingCallback(callbackURL)

        #expect(outcome == .authenticated(expected))
        #expect(coordinator.currentSession == expected)
        #expect(coordinator.state == .authenticated(expected))
        #expect(await exchanger.receivedCode == "authcode99")
        #expect(await exchanger.receivedVerifier == pkce.codeVerifier)

        let errorURL = try #require(
            URL(string: "rhyvia://auth/callback?error=access_denied&error_description=User%20cancelled")
        )
        let errorOutcome = await coordinator.handleIncomingCallback(errorURL)
        #expect(errorOutcome == .error(code: "access_denied", description: "User cancelled"))
        #expect(coordinator.authErrorMessage == "User cancelled")

        let recoveryURL = try #require(URL(string: "https://rhyvia.fishu.io.vn/auth/reset-password?code=rec123"))
        let recoveryOutcome = await coordinator.handleIncomingCallback(recoveryURL)
        #expect(recoveryOutcome == .passwordRecovery(code: "rec123"))
        #expect(coordinator.pendingRecoveryCode == "rec123")

        await coordinator.signOutLocally()
        #expect(coordinator.currentSession == nil)
        #expect(coordinator.state == .guest)
        #expect(await wiper.wipeCount == 1)
    }

    @Test("SupabaseAuthClient exchanges PKCE codes when configured and degrades cleanly when unconfigured")
    func supabaseAuthClientExchange() async throws {
        let unconfiguredEnv = RhyviaEnvironment(
            name: "dev",
            webOrigin: "http://localhost:3000",
            supabaseURL: "",
            supabaseAnonKey: "",
            oauthCallbackScheme: "rhyvia-dev"
        )
        let unconfiguredClient = SupabaseAuthClient(environment: unconfiguredEnv)
        #expect(try await unconfiguredClient.exchangeCode(code: "abc", codeVerifier: "ver") == nil)

        let configuredEnv = RhyviaEnvironment(
            name: "staging",
            webOrigin: "https://rhyvia-staging.vercel.app",
            supabaseURL: "https://dfngybicrsbgbdwcefin.supabase.co",
            supabaseAnonKey: "anon-key",
            oauthCallbackScheme: "rhyvia-staging"
        )
        let json = """
        {
          "access_token": "acc-123",
          "refresh_token": "ref-456",
          "expires_in": 3600,
          "user": { "id": "11111111-1111-4111-8111-111111111111", "email": "p@rhyvia.app" }
        }
        """
        let client = SupabaseAuthClient(
            loader: MockAuthHTTPLoader(statusCode: 200, responseBody: Data(json.utf8)),
            environment: configuredEnv,
            appVersion: "0.1.0",
            clock: { 1_000 }
        )
        let session = try await client.exchangeCode(code: "pkce-code", codeVerifier: "pkce-verifier")
        #expect(session?.userID == "11111111-1111-4111-8111-111111111111")
        #expect(session?.accessToken == "acc-123")
        #expect(session?.expiresAtEpochSec == 4_600)
    }
}
