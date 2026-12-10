import Foundation
import Testing
import RhyviaAuth
import RhyviaNetworking

private actor TestPKCETokenStore: AuthTokenStore {
    var session: StoredAuthSession?
    var pendingAttempt: PendingPKCEAttempt?
    var clearCount = 0

    func readSession() async -> StoredAuthSession? { session }

    func writeSession(_ session: StoredAuthSession) async throws {
        self.session = session
    }

    func savePendingPKCE(state: String, codeVerifier: String) async throws {
        pendingAttempt = PendingPKCEAttempt(
            state: state,
            codeVerifier: codeVerifier,
            expiresAtEpochSec: TimeInterval.greatestFiniteMagnitude
        )
    }

    func savePendingPKCEAttempt(_ attempt: PendingPKCEAttempt) async throws {
        pendingAttempt = attempt
    }

    func consumePendingPKCE(state: String) async -> String? {
        await consumePendingPKCEAttempt(expectedState: state, nowEpochSec: 0)
    }

    func consumePendingPKCEAttempt(expectedState: String?, nowEpochSec: TimeInterval) async -> String? {
        if let expectedState, expectedState.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return nil
        }
        guard let current = pendingAttempt else { return nil }
        if current.isExpired(nowEpochSec: nowEpochSec) {
            pendingAttempt = nil
            return nil
        }
        if let expectedState, current.state != expectedState {
            return nil
        }
        pendingAttempt = nil
        return current.codeVerifier
    }

    func clearAll() async {
        session = nil
        pendingAttempt = nil
        clearCount += 1
    }
}

private actor CountingCodeExchanger: AuthTokenRefresher, AuthCodeExchanging {
    private(set) var exchangeCount = 0
    private(set) var receivedVerifiers: [String?] = []
    private let sessionToReturn: StoredAuthSession
    private var gateContinuation: CheckedContinuation<Void, Never>?
    private var gateEnteredContinuation: CheckedContinuation<Void, Never>?
    private var gateEntered = false
    private var gateReleased = false
    private let shouldGateFirstCall: Bool

    init(sessionToReturn: StoredAuthSession, shouldGateFirstCall: Bool = false) {
        self.sessionToReturn = sessionToReturn
        self.shouldGateFirstCall = shouldGateFirstCall
    }

    func refresh(refreshToken: String) async throws -> StoredAuthSession? {
        sessionToReturn
    }

    func exchangeCode(code: String, codeVerifier: String?) async throws -> StoredAuthSession? {
        exchangeCount += 1
        receivedVerifiers.append(codeVerifier)
        if shouldGateFirstCall && exchangeCount == 1 {
            gateEntered = true
            gateEnteredContinuation?.resume()
            gateEnteredContinuation = nil
            if !gateReleased {
                await withCheckedContinuation { continuation in
                    gateContinuation = continuation
                }
            }
        }
        return sessionToReturn
    }

    func waitUntilGateEntered() async {
        if gateEntered { return }
        await withCheckedContinuation { continuation in
            gateEnteredContinuation = continuation
        }
    }

    func releaseGate() {
        gateReleased = true
        gateContinuation?.resume()
        gateContinuation = nil
    }
}

private actor NoOpCacheWiper: AccountCacheWiper {
    func wipeAccountScopedCaches() async {}
}

private final class LockedClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: TimeInterval

    init(_ start: TimeInterval) {
        self.current = start
    }

    func set(_ value: TimeInterval) {
        lock.lock()
        current = value
        lock.unlock()
    }

    func now() -> TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return current
    }
}

@Suite("OAuth PKCE Sign-In & Code-Only Callback Compatibility")
struct OAuthPKCECompatTests {
    private let stagingEnv = RhyviaEnvironment(
        name: "staging",
        webOrigin: "https://rhyvia-staging.vercel.app",
        supabaseURL: "https://dfngybicrsbgbdwcefin.supabase.co",
        supabaseAnonKey: "anon-key",
        oauthCallbackScheme: "rhyvia-staging"
    )
    private let prodEnv = RhyviaEnvironment(
        name: "prod",
        webOrigin: "https://rhyvia.fishu.io.vn",
        supabaseURL: "https://dfngybicrsbgbdwcefin.supabase.co",
        supabaseAnonKey: "anon-key",
        oauthCallbackScheme: "rhyvia"
    )
    private let sampleSession = StoredAuthSession(
        userID: "user-pkce",
        accessToken: "jwt-pkce",
        refreshToken: "rt-pkce",
        expiresAtEpochSec: 9_000,
        email: "pkce@rhyvia.app"
    )

    @Test("Builds Discord and Google OAuth authorize URLs only when Supabase is configured")
    func authorizeURLShape() throws {
        let discordURL = try #require(
            prodEnv.supabaseOAuthAuthorizeURL(provider: .discord, codeChallenge: "challenge-abc")
        )
        let components = try #require(URLComponents(url: discordURL, resolvingAgainstBaseURL: false))
        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(components.path == "/auth/v1/authorize")
        #expect(items["provider"] == "discord")
        #expect(items["redirect_to"] == "rhyvia://auth/callback")
        #expect(items["code_challenge"] == "challenge-abc")
        #expect(items["code_challenge_method"] == "S256")

        let googleURL = try #require(
            prodEnv.supabaseOAuthAuthorizeURL(provider: .google, codeChallenge: "challenge-abc")
        )
        #expect(googleURL.absoluteString.contains("provider=google"))

        let unconfigured = RhyviaEnvironment(
            name: "dev",
            webOrigin: "http://localhost:3000",
            supabaseURL: "",
            supabaseAnonKey: "",
            oauthCallbackScheme: "rhyvia-dev"
        )
        #expect(unconfigured.supabaseOAuthAuthorizeURL(provider: .discord, codeChallenge: "challenge-abc") == nil)
    }

    @Test("Parser distinguishes omitted state from blank state and checks exact build environment")
    func parserStateAndEnvironmentMatching() throws {
        let omittedURL = try #require(URL(string: "rhyvia://auth/callback?code=c1"))
        #expect(AuthCallbackParser.parse(omittedURL) == .authorizationCode(code: "c1", state: nil))

        let blankEqualsURL = try #require(URL(string: "rhyvia://auth/callback?code=c1&state="))
        #expect(AuthCallbackParser.parse(blankEqualsURL) == .authorizationCode(code: "c1", state: ""))

        let bareStateURL = try #require(URL(string: "rhyvia://auth/callback?code=c1&state"))
        #expect(AuthCallbackParser.parse(bareStateURL) == .authorizationCode(code: "c1", state: ""))

        let prodHTTPS = try #require(URL(string: "https://rhyvia.fishu.io.vn/auth/callback?code=c1"))
        let stagingCustom = try #require(URL(string: "rhyvia-staging://auth/callback?code=c1"))
        let stagingHTTPS = try #require(URL(string: "https://rhyvia-staging.vercel.app/auth/callback?code=c1"))

        #expect(AuthCallbackParser.isExactCallback(omittedURL, for: prodEnv))
        #expect(AuthCallbackParser.isExactCallback(prodHTTPS, for: prodEnv))
        #expect(!AuthCallbackParser.isExactCallback(stagingCustom, for: prodEnv))
        #expect(!AuthCallbackParser.isExactCallback(stagingHTTPS, for: prodEnv))
    }

    @Test("Accepts omitted-state callback on exact env and rejects wrong-env/blank/mismatched without consuming PKCE")
    @MainActor
    func codeOnlyAndNonDestructiveRejections() async throws {
        let store = TestPKCETokenStore()
        let exchanger = CountingCodeExchanger(sessionToReturn: sampleSession)
        let coordinator = AuthSessionCoordinator(
            tokenStore: store,
            refresher: exchanger,
            cacheWiper: NoOpCacheWiper(),
            codeExchanger: exchanger,
            environment: stagingEnv,
            clock: { 1_000 }
        )

        #expect(try await coordinator.beginOAuthSignIn(provider: .discord) != nil)
        #expect(await store.pendingAttempt != nil)

        let wrongEnv = try #require(URL(string: "rhyvia://auth/callback?code=code-1"))
        if case .error(let code, _) = await coordinator.handleIncomingCallback(wrongEnv) {
            #expect(code == "invalid_callback")
        } else {
            Issue.record("Expected invalid_callback for wrong environment")
        }

        let blankState = try #require(URL(string: "rhyvia-staging://auth/callback?code=code-1&state="))
        if case .error(let code, _) = await coordinator.handleIncomingCallback(blankState) {
            #expect(code == "invalid_state")
        } else {
            Issue.record("Expected invalid_state for blank state")
        }

        let mismatched = try #require(URL(string: "rhyvia-staging://auth/callback?code=code-1&state=wrong"))
        if case .error(let code, _) = await coordinator.handleIncomingCallback(mismatched) {
            #expect(code == "invalid_state")
        } else {
            Issue.record("Expected invalid_state for mismatched state")
        }
        #expect(await store.pendingAttempt != nil)
        #expect(await exchanger.exchangeCount == 0)

        let validCodeOnly = try #require(URL(string: "rhyvia-staging://auth/callback?code=code-1"))
        #expect(await coordinator.handleIncomingCallback(validCodeOnly) == .authenticated(sampleSession))
        #expect(await exchanger.exchangeCount == 1)
        #expect(await exchanger.receivedVerifiers.allSatisfy { $0 != nil && $0?.isEmpty == false })
        #expect(await store.pendingAttempt == nil)
    }

    @Test("Rejects expired PKCE without calling exchanger and deduplicates duplicate callbacks to one exchange")
    @MainActor
    func expiredPKCEAndDuplicateCallbackDedupe() async throws {
        let clock = LockedClock(1_000)
        let store = TestPKCETokenStore()
        let exchanger = CountingCodeExchanger(sessionToReturn: sampleSession, shouldGateFirstCall: true)
        let coordinator = AuthSessionCoordinator(
            tokenStore: store,
            refresher: exchanger,
            cacheWiper: NoOpCacheWiper(),
            codeExchanger: exchanger,
            environment: stagingEnv,
            clock: { clock.now() }
        )

        _ = try await coordinator.beginOAuthSignIn(provider: .google)
        clock.set(1_601)
        let expiredURL = try #require(URL(string: "rhyvia-staging://auth/callback?code=expired-1"))
        let expiredOutcome = await coordinator.handleIncomingCallback(expiredURL)
        #expect(expiredOutcome == .error(
            code: "invalid_state",
            description: "Sign-in state expired or did not match. Please start sign-in again."
        ))
        #expect(await exchanger.exchangeCount == 0)

        _ = try await coordinator.beginOAuthSignIn(provider: .google)
        let duplicateURL = try #require(URL(string: "rhyvia-staging://auth/callback?code=dup-code"))
        let firstTask = Task { await coordinator.handleIncomingCallback(duplicateURL) }
        await exchanger.waitUntilGateEntered()
        let secondTask = Task { await coordinator.handleIncomingCallback(duplicateURL) }
        await Task.yield()
        await exchanger.releaseGate()

        let firstOutcome = await firstTask.value
        let secondOutcome = await secondTask.value
        let thirdOutcome = await coordinator.handleIncomingCallback(duplicateURL)

        #expect(firstOutcome == .authenticated(sampleSession))
        #expect(secondOutcome == .authenticated(sampleSession))
        #expect(thirdOutcome == .authenticated(sampleSession))
        #expect(await exchanger.exchangeCount == 1)
    }
}
