import Foundation
import Observation
import RhyviaCore
import RhyviaNetworking

public enum AuthState: Equatable, Sendable {
    case loading
    case guest
    case authenticated(StoredAuthSession)
}

public enum AuthCallbackOutcome: Equatable, Sendable {
    case authenticated(StoredAuthSession)
    case passwordRecovery(code: String)
    case error(code: String, description: String?)
    case ignored
}

public enum TokenRefreshResult: Equatable, Sendable {
    case refreshed(StoredAuthSession)
    case invalidSession(errorCode: String, message: String?)
    case transientOrAmbiguousFailure(String?)
}

public protocol AuthTokenRefresher: Sendable {
    func refresh(refreshToken: String) async throws -> StoredAuthSession?
    func refreshDetailed(refreshToken: String) async -> TokenRefreshResult
}

public extension AuthTokenRefresher {
    func refreshDetailed(refreshToken: String) async -> TokenRefreshResult {
        do {
            if let session = try await refresh(refreshToken: refreshToken) {
                return .refreshed(session)
            }
            return .transientOrAmbiguousFailure("Token refresh did not return a session.")
        } catch {
            return .transientOrAmbiguousFailure(error.localizedDescription)
        }
    }
}

public protocol AuthSessionRevoking: Sendable {
    func revokeCurrentSession(accessToken: String) async -> Bool
}

public protocol AuthCodeExchanging: Sendable {
    func exchangeCode(code: String, codeVerifier: String?) async throws -> StoredAuthSession?
}

public protocol AccountCacheWiper: Sendable {
    func wipeAccountScopedCaches() async
}

@MainActor
@Observable
public final class AuthSessionCoordinator {
    public private(set) var state: AuthState = .loading
    public private(set) var lastCallbackResult: AuthCallbackResult?
    public private(set) var pendingRecoveryCode: String?
    public internal(set) var authErrorMessage: String?

    let tokenStore: any AuthTokenStore
    private let refresher: any AuthTokenRefresher
    let codeExchanger: (any AuthCodeExchanging)?
    private let cacheWiper: any AccountCacheWiper
    let environment: RhyviaEnvironment?
    private let sessionRevoker: (any AuthSessionRevoking)?
    private let logoutTimeoutNanoseconds: UInt64
    let clock: @Sendable () -> TimeInterval
    private var sessionGeneration: UInt64 = 0
    private var inFlightRefreshTask: Task<StoredAuthSession?, Never>?
    private var inFlightRefreshGeneration: UInt64?
    var inFlightCodeTasks: [String: Task<AuthCallbackOutcome, Never>] = [:]
    var completedCodeOutcomes: [String: AuthCallbackOutcome] = [:]
    var completedCodeOrder: [String] = []

    public var currentSession: StoredAuthSession? {
        if case .authenticated(let session) = state {
            return session
        }
        return nil
    }

    public init(
        tokenStore: any AuthTokenStore,
        refresher: any AuthTokenRefresher,
        cacheWiper: any AccountCacheWiper,
        codeExchanger: (any AuthCodeExchanging)? = nil,
        environment: RhyviaEnvironment? = nil,
        sessionRevoker: (any AuthSessionRevoking)? = nil,
        logoutTimeoutNanoseconds: UInt64 = 5_000_000_000,
        clock: @escaping @Sendable () -> TimeInterval = { Date().timeIntervalSince1970 }
    ) {
        self.tokenStore = tokenStore
        self.refresher = refresher
        self.codeExchanger = codeExchanger
        self.cacheWiper = cacheWiper
        self.environment = environment
        self.sessionRevoker = sessionRevoker
        self.logoutTimeoutNanoseconds = logoutTimeoutNanoseconds
        self.clock = clock
    }

    public func restoreSession() async {
        guard let stored = await tokenStore.readSession() else {
            state = .guest
            return
        }
        if !stored.isExpired(nowEpochSec: clock()) {
            state = .authenticated(stored)
            return
        }
        let valid = await ensureValidSession()
        if valid == nil, state == .loading {
            state = .guest
        }
    }

    public func ensureValidSession() async -> StoredAuthSession? {
        if let active = currentSession, !active.isExpired(nowEpochSec: clock()) {
            return active
        }
        if let existingTask = inFlightRefreshTask, inFlightRefreshGeneration == sessionGeneration {
            return await existingTask.value
        }
        let expectedGeneration = sessionGeneration
        let task = Task<StoredAuthSession?, Never> { @MainActor in
            await performCoalescedRefresh(expectedGeneration: expectedGeneration)
        }
        inFlightRefreshTask = task
        inFlightRefreshGeneration = expectedGeneration
        return await task.value
    }

    public func beginPKCEFlow() async throws -> PKCEPair {
        let pair = PKCEHelper.generate()
        try await tokenStore.savePendingPKCEAttempt(
            PendingPKCEAttempt(
                state: pair.state,
                codeVerifier: pair.codeVerifier,
                expiresAtEpochSec: clock() + Self.pkceTTLSeconds
            )
        )
        return pair
    }

    public func beginOAuthSignIn(
        provider: OAuthProvider,
        environment overrideEnvironment: RhyviaEnvironment? = nil
    ) async throws -> URL? {
        guard let resolvedEnv = overrideEnvironment ?? environment,
              resolvedEnv.isSupabaseConfigured,
              !resolvedEnv.oauthCallbackScheme.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let pair = try await beginPKCEFlow()
        return resolvedEnv.supabaseOAuthAuthorizeURL(provider: provider, codeChallenge: pair.codeChallenge)
    }

    public func onSessionEstablished(_ session: StoredAuthSession) async throws {
        let previousUserID = currentSession?.userID
        try await tokenStore.writeSession(session)
        sessionGeneration &+= 1
        inFlightRefreshTask = nil
        inFlightRefreshGeneration = nil
        if let previousUserID, previousUserID != session.userID {
            await cacheWiper.wipeAccountScopedCaches()
        }
        authErrorMessage = nil
        pendingRecoveryCode = nil
        state = .authenticated(session)
    }

    @discardableResult
    public func handleIncomingCallback(_ url: URL) async -> AuthCallbackOutcome {
        let parsed = AuthCallbackParser.parse(url)
        guard parsed != .ignored else { return .ignored }
        lastCallbackResult = parsed

        switch parsed {
        case .error(let code, let description):
            authErrorMessage = description ?? "Authentication failed (\(code))."
            return .error(code: code, description: description)
        case .passwordRecovery(let code):
            pendingRecoveryCode = code
            authErrorMessage = nil
            return .passwordRecovery(code: code)
        case .authorizationCode(let code, let callbackState):
            return await completeAuthorizationCode(code: code, callbackState: callbackState, callbackURL: url)
        case .ignored:
            return .ignored
        }
    }

    public func clearAuthNotices() {
        authErrorMessage = nil
        pendingRecoveryCode = nil
    }

    public func signOut(
        beforeServerRevoke: (@Sendable (StoredAuthSession) async -> Void)? = nil
    ) async {
        let captured = await invalidateLocalSession(errorMessage: nil)
        guard let captured else { return }
        if let beforeServerRevoke {
            await runBoundedCleanup(timeoutNanoseconds: logoutTimeoutNanoseconds) {
                await beforeServerRevoke(captured)
            }
        }
        if let revoker = sessionRevoker {
            await runBoundedCleanup(timeoutNanoseconds: logoutTimeoutNanoseconds) {
                _ = await revoker.revokeCurrentSession(accessToken: captured.accessToken)
            }
        }
    }

    public func signOutLocally() async {
        _ = await invalidateLocalSession(errorMessage: nil)
    }
}

private extension AuthSessionCoordinator {
    func invalidateLocalSession(errorMessage: String?) async -> StoredAuthSession? {
        let activeSnapshot = currentSession
        sessionGeneration &+= 1
        inFlightRefreshTask = nil
        inFlightRefreshGeneration = nil
        pendingRecoveryCode = nil
        authErrorMessage = errorMessage
        state = .guest

        let storedSnapshot: StoredAuthSession?
        if let activeSnapshot {
            storedSnapshot = activeSnapshot
        } else {
            storedSnapshot = await tokenStore.readSession()
        }
        await tokenStore.clearAll()
        await cacheWiper.wipeAccountScopedCaches()
        return storedSnapshot
    }

    func performCoalescedRefresh(expectedGeneration: UInt64) async -> StoredAuthSession? {
        defer {
            if inFlightRefreshGeneration == expectedGeneration {
                inFlightRefreshTask = nil
                inFlightRefreshGeneration = nil
            }
        }
        let candidate: StoredAuthSession?
        if let active = currentSession {
            candidate = active
        } else {
            candidate = await tokenStore.readSession()
        }
        guard sessionGeneration == expectedGeneration, let candidate else { return nil }
        if !candidate.isExpired(nowEpochSec: clock()) {
            state = .authenticated(candidate)
            return candidate
        }
        let result = await refresher.refreshDetailed(refreshToken: candidate.refreshToken)
        guard sessionGeneration == expectedGeneration else { return nil }
        return await applyRefreshResult(result, expectedGeneration: expectedGeneration)
    }

    func applyRefreshResult(
        _ result: TokenRefreshResult,
        expectedGeneration: UInt64
    ) async -> StoredAuthSession? {
        switch result {
        case .refreshed(let refreshed):
            do {
                try await tokenStore.writeSession(refreshed)
            } catch {
                authErrorMessage = "Could not securely store your refreshed session."
                return nil
            }
            guard sessionGeneration == expectedGeneration else { return nil }
            authErrorMessage = nil
            state = .authenticated(refreshed)
            return refreshed
        case .invalidSession:
            _ = await invalidateLocalSession(errorMessage: "Your session expired. Please sign in again.")
            return nil
        case .transientOrAmbiguousFailure:
            if state == .loading {
                state = .guest
            }
            return nil
        }
    }

    func runBoundedCleanup(
        timeoutNanoseconds: UInt64,
        operation: @escaping @Sendable () async -> Void
    ) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                await operation()
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: timeoutNanoseconds)
            }
            _ = await group.next()
            group.cancelAll()
        }
    }
}
