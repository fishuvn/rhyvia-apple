import Foundation
import Testing
import RhyviaAuth
import RhyviaNetworking

private enum MockWriteFailure: Error {
    case keychainLocked
}

private actor LifecycleTokenStore: AuthTokenStore {
    var session: StoredAuthSession?
    var clearCount = 0
    var failWrite = false

    init(session: StoredAuthSession? = nil) {
        self.session = session
    }

    func setFailWrite(_ value: Bool) {
        failWrite = value
    }

    func readSession() async -> StoredAuthSession? { session }

    func writeSession(_ session: StoredAuthSession) async throws {
        if failWrite { throw MockWriteFailure.keychainLocked }
        self.session = session
    }

    func savePendingPKCE(state: String, codeVerifier: String) async throws {}
    func consumePendingPKCE(state: String) async -> String? { nil }

    func clearAll() async {
        session = nil
        clearCount += 1
    }
}

private actor TrackingLifecycleWiper: AccountCacheWiper {
    private(set) var wipeCount = 0
    func wipeAccountScopedCaches() async { wipeCount += 1 }
}

private actor ControlledAuthHTTPLoader: HTTPDataLoader {
    private(set) var refreshCalls = 0
    private(set) var logoutRequests: [URLRequest] = []
    private let statusCode: Int
    private let body: Data
    private let throwURLError: Bool
    private let gateRefresh: Bool
    private let gateLogout: Bool
    private var refreshGate: CheckedContinuation<Void, Never>?
    private var refreshEnteredGate: CheckedContinuation<Void, Never>?
    private var refreshEntered = false
    private var refreshReleased = false
    private var logoutGate: CheckedContinuation<Void, Never>?
    private var logoutEnteredGate: CheckedContinuation<Void, Never>?
    private var logoutEntered = false
    private var logoutReleased = false

    init(
        statusCode: Int = 200,
        body: Data = Data(),
        throwURLError: Bool = false,
        gateRefresh: Bool = false,
        gateLogout: Bool = false
    ) {
        self.statusCode = statusCode
        self.body = body
        self.throwURLError = throwURLError
        self.gateRefresh = gateRefresh
        self.gateLogout = gateLogout
    }

    func waitUntilRefreshEntered() async {
        if refreshEntered { return }
        await withCheckedContinuation { continuation in refreshEnteredGate = continuation }
    }

    func releaseRefresh() {
        refreshReleased = true
        refreshGate?.resume()
        refreshGate = nil
    }

    func waitUntilLogoutEntered() async {
        if logoutEntered { return }
        await withCheckedContinuation { continuation in logoutEnteredGate = continuation }
    }

    func releaseLogout() {
        logoutReleased = true
        logoutGate?.resume()
        logoutGate = nil
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        if url.path.hasSuffix("/auth/v1/logout") {
            logoutRequests.append(request)
            if gateLogout {
                logoutEntered = true
                logoutEnteredGate?.resume()
                logoutEnteredGate = nil
                if !logoutReleased {
                    await withCheckedContinuation { continuation in logoutGate = continuation }
                }
            }
            let resp = HTTPURLResponse(url: url, statusCode: 204, httpVersion: nil, headerFields: nil)
            return (Data(), resp ?? URLResponse())
        }
        refreshCalls += 1
        if gateRefresh {
            refreshEntered = true
            refreshEnteredGate?.resume()
            refreshEnteredGate = nil
            if !refreshReleased {
                await withCheckedContinuation { continuation in refreshGate = continuation }
            }
        }
        if throwURLError { throw URLError(.notConnectedToInternet) }
        let resp = HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )
        return (body, resp ?? URLResponse())
    }
}

private struct RefreshErrorCase {
    let statusCode: Int
    let body: String
    let throwURLError: Bool
}

@Suite("Session Refresh Coalescing, Preservation & Scoped Sign-Out")
struct SessionRefreshLifecycleTests {
    private let env = RhyviaEnvironment(
        name: "staging",
        webOrigin: "https://rhyvia-staging.vercel.app",
        supabaseURL: "https://dfngybicrsbgbdwcefin.supabase.co",
        supabaseAnonKey: "anon-key",
        oauthCallbackScheme: "rhyvia-staging"
    )
    private let expiredSession = StoredAuthSession(
        userID: "user-1",
        accessToken: "expired-jwt",
        refreshToken: "old-refresh",
        expiresAtEpochSec: 500
    )
    private let rotatedPayload = Data(
        """
        {
          "access_token": "rotated-jwt",
          "refresh_token": "rotated-refresh",
          "expires_at": 9000,
          "user": { "id": "user-1", "email": "u1@rhyvia.app" }
        }
        """.utf8
    )

    @Test("Coalesces concurrent ensureValidSession calls into a single refresh request")
    @MainActor
    func coalescesConcurrentRefreshes() async {
        let loader = ControlledAuthHTTPLoader(statusCode: 200, body: rotatedPayload, gateRefresh: true)
        let client = SupabaseAuthClient(loader: loader, environment: env, clock: { 1_000 })
        let store = LifecycleTokenStore(session: expiredSession)
        let coordinator = AuthSessionCoordinator(
            tokenStore: store,
            refresher: client,
            cacheWiper: TrackingLifecycleWiper(),
            sessionRevoker: client,
            clock: { 1_000 }
        )

        let tasks = (0..<5).map { _ in Task { await coordinator.ensureValidSession() } }
        await loader.waitUntilRefreshEntered()
        await Task.yield()
        await loader.releaseRefresh()

        var tokens: [String?] = []
        for task in tasks { tokens.append(await task.value?.accessToken) }
        #expect(await loader.refreshCalls == 1)
        #expect(tokens.allSatisfy { $0 == "rotated-jwt" })
    }

    @Test("Preserves Keychain credentials on generic 400/401, 503, and URLError without reusing expired token")
    @MainActor
    func preservesCredentialsOnAmbiguousOrTransientErrors() async {
        let cases = [
            RefreshErrorCase(
                statusCode: 400,
                body: #"{"error":"invalid_grant","error_description":"Ambiguous"}"#,
                throwURLError: false
            ),
            RefreshErrorCase(statusCode: 401, body: #"{"message":"Gateway header mismatch"}"#, throwURLError: false),
            RefreshErrorCase(statusCode: 503, body: #"{"message":"Upstream unavailable"}"#, throwURLError: false),
            RefreshErrorCase(statusCode: 0, body: "", throwURLError: true),
        ]
        for testCase in cases {
            let loader = ControlledAuthHTTPLoader(
                statusCode: testCase.statusCode,
                body: Data(testCase.body.utf8),
                throwURLError: testCase.throwURLError
            )
            let client = SupabaseAuthClient(loader: loader, environment: env, clock: { 1_000 })
            let store = LifecycleTokenStore(session: expiredSession)
            let wiper = TrackingLifecycleWiper()
            let coordinator = AuthSessionCoordinator(
                tokenStore: store,
                refresher: client,
                cacheWiper: wiper,
                sessionRevoker: client,
                clock: { 1_000 }
            )

            let resolved = await coordinator.ensureValidSession()
            #expect(resolved == nil)
            #expect(await store.session == expiredSession)
            #expect(await store.clearCount == 0)
            #expect(await wiper.wipeCount == 0)
        }
    }

    @Test("Clears Keychain and sets notice only on documented Supabase invalid-session error codes")
    @MainActor
    func clearsCredentialsOnDocumentedInvalidSessionCodes() async {
        let codes = ["refresh_token_not_found", "refresh_token_already_used", "session_expired"]
        for errorCode in codes {
            let body = Data(#"{"error_code":"\#(errorCode)","msg":"Invalid session"}"#.utf8)
            let loader = ControlledAuthHTTPLoader(statusCode: 400, body: body)
            let client = SupabaseAuthClient(loader: loader, environment: env, clock: { 1_000 })
            let store = LifecycleTokenStore(session: expiredSession)
            let wiper = TrackingLifecycleWiper()
            let coordinator = AuthSessionCoordinator(
                tokenStore: store,
                refresher: client,
                cacheWiper: wiper,
                sessionRevoker: client,
                clock: { 1_000 }
            )

            let resolved = await coordinator.ensureValidSession()
            #expect(resolved == nil)
            #expect(coordinator.state == .guest)
            #expect(coordinator.authErrorMessage != nil)
            #expect(await store.session == nil)
            #expect(await wiper.wipeCount == 1)
        }
    }

    @Test("Keychain write error during refresh does not desync coordinator into authenticated state")
    @MainActor
    func keychainWriteErrorDoesNotDesyncState() async {
        let loader = ControlledAuthHTTPLoader(statusCode: 200, body: rotatedPayload)
        let client = SupabaseAuthClient(loader: loader, environment: env, clock: { 1_000 })
        let store = LifecycleTokenStore(session: expiredSession)
        await store.setFailWrite(true)
        let coordinator = AuthSessionCoordinator(
            tokenStore: store,
            refresher: client,
            cacheWiper: TrackingLifecycleWiper(),
            clock: { 1_000 }
        )

        let resolved = await coordinator.ensureValidSession()
        #expect(resolved == nil)
        #expect(coordinator.currentSession == nil)
        #expect(coordinator.authErrorMessage != nil)
    }

    @Test("signOut invalidates locally before bounded scope=local logout and blocks late refresh restoration")
    @MainActor
    func signOutImmediateLocalWipeAndLateRefreshFencing() async {
        let loader = ControlledAuthHTTPLoader(
            statusCode: 200,
            body: rotatedPayload,
            gateRefresh: true,
            gateLogout: true
        )
        let client = SupabaseAuthClient(loader: loader, environment: env, clock: { 1_000 })
        let store = LifecycleTokenStore(session: expiredSession)
        let coordinator = AuthSessionCoordinator(
            tokenStore: store,
            refresher: client,
            cacheWiper: TrackingLifecycleWiper(),
            sessionRevoker: client,
            logoutTimeoutNanoseconds: 2_000_000_000,
            clock: { 1_000 }
        )

        let lateRefresh = Task { await coordinator.ensureValidSession() }
        await loader.waitUntilRefreshEntered()

        let signOutTask = Task { await coordinator.signOut() }
        await loader.waitUntilLogoutEntered()

        #expect(coordinator.state == .guest)
        #expect(await store.session == nil)

        await loader.releaseRefresh()
        #expect(await lateRefresh.value == nil)
        #expect(coordinator.state == .guest)
        #expect(await store.session == nil)

        await loader.releaseLogout()
        await signOutTask.value
        let logoutReqs = await loader.logoutRequests
        #expect(logoutReqs.count == 1)
        #expect(logoutReqs.first?.url?.absoluteString.contains("scope=local") == true)
        #expect(logoutReqs.first?.value(forHTTPHeaderField: "Authorization") == "Bearer expired-jwt")
        #expect(logoutReqs.first?.value(forHTTPHeaderField: "apikey") == "anon-key")
    }
}
