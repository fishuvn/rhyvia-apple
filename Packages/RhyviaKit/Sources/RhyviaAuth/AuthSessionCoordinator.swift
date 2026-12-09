import AuthenticationServices
import Foundation
import Observation
import RhyviaCore
import RhyviaNetworking
#if canImport(UIKit)
import UIKit
#endif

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

public enum IncomingURLRoute: Equatable, Sendable {
    case authCallback(AuthCallbackResult)
    case deepLink(RhyviaDeepLink)
    case ignored
}

/// Unified entry router for `.onOpenURL` handling OAuth callbacks and Universal Links.
public enum IncomingURLRouter {
    public static func route(_ url: URL) -> IncomingURLRoute {
        let authResult = AuthCallbackParser.parse(url)
        if authResult != .ignored {
            return .authCallback(authResult)
        }
        if let deepLink = DeepLinkValidator.parse(url: url) {
            return .deepLink(deepLink)
        }
        return .ignored
    }
}

public protocol AuthTokenRefresher: Sendable {
    func refresh(refreshToken: String) async throws -> StoredAuthSession?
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
    public private(set) var authErrorMessage: String?

    private let tokenStore: any AuthTokenStore
    private let refresher: any AuthTokenRefresher
    private let codeExchanger: (any AuthCodeExchanging)?
    private let cacheWiper: any AccountCacheWiper
    private let environment: RhyviaEnvironment?
    private let clock: @Sendable () -> TimeInterval
    private var inFlightCodeTasks: [String: Task<AuthCallbackOutcome, Never>] = [:]
    private var completedCodeOutcomes: [String: AuthCallbackOutcome] = [:]
    private var completedCodeOrder: [String] = []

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
        clock: @escaping @Sendable () -> TimeInterval = { Date().timeIntervalSince1970 }
    ) {
        self.tokenStore = tokenStore
        self.refresher = refresher
        self.codeExchanger = codeExchanger
        self.cacheWiper = cacheWiper
        self.environment = environment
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
        if let refreshed = try? await refresher.refresh(refreshToken: stored.refreshToken) {
            try? await tokenStore.writeSession(refreshed)
            state = .authenticated(refreshed)
        } else {
            await signOutLocally()
        }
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
        try await tokenStore.writeSession(session)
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

    public func signOutLocally() async {
        await tokenStore.clearAll()
        await cacheWiper.wipeAccountScopedCaches()
        pendingRecoveryCode = nil
        authErrorMessage = nil
        state = .guest
    }
}

private extension AuthSessionCoordinator {
    static let pkceTTLSeconds: TimeInterval = 600
    static let maxRecordedAuthCodes = 64

    func completeAuthorizationCode(
        code: String,
        callbackState: String?,
        callbackURL: URL
    ) async -> AuthCallbackOutcome {
        if let cached = completedCodeOutcomes[code] {
            return cached
        }
        if let existingTask = inFlightCodeTasks[code] {
            return await existingTask.value
        }

        let task = Task<AuthCallbackOutcome, Never> { @MainActor in
            await executeAuthorizationCodeExchange(
                code: code,
                callbackState: callbackState,
                callbackURL: callbackURL
            )
        }
        inFlightCodeTasks[code] = task
        let outcome = await task.value
        inFlightCodeTasks.removeValue(forKey: code)
        return outcome
    }

    func executeAuthorizationCodeExchange(
        code: String,
        callbackState: String?,
        callbackURL: URL
    ) async -> AuthCallbackOutcome {
        if let rejection = validateCallbackEnvelope(callbackState: callbackState, callbackURL: callbackURL) {
            authErrorMessage = rejection.description
            return .error(code: rejection.code, description: rejection.description)
        }

        let trimmedState = callbackState?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let codeVerifier = await tokenStore.consumePendingPKCEAttempt(
            expectedState: trimmedState,
            nowEpochSec: clock()
        ), !codeVerifier.isEmpty else {
            let message = "Sign-in state expired or did not match. Please start sign-in again."
            authErrorMessage = message
            return .error(code: "invalid_state", description: message)
        }

        guard let codeExchanger else {
            let message = "OAuth sign-in exchange is not configured in this build."
            authErrorMessage = message
            let outcome: AuthCallbackOutcome = .error(code: "exchange_unavailable", description: message)
            recordCompletedCode(code, outcome: outcome)
            return outcome
        }

        let outcome = await runCodeExchange(code: code, codeVerifier: codeVerifier, exchanger: codeExchanger)
        recordCompletedCode(code, outcome: outcome)
        return outcome
    }

    func validateCallbackEnvelope(
        callbackState: String?,
        callbackURL: URL
    ) -> (code: String, description: String)? {
        if let callbackState, callbackState.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (
                code: "invalid_state",
                description: "Sign-in state expired or did not match. Please start sign-in again."
            )
        }
        if callbackState == nil {
            guard let environment, AuthCallbackParser.isExactCallback(callbackURL, for: environment) else {
                return (
                    code: "invalid_callback",
                    description: "Sign-in callback did not match this build environment."
                )
            }
        } else if let environment, !AuthCallbackParser.isExactCallback(callbackURL, for: environment) {
            return (
                code: "invalid_callback",
                description: "Sign-in callback did not match this build environment."
            )
        }
        return nil
    }

    func runCodeExchange(
        code: String,
        codeVerifier: String,
        exchanger: any AuthCodeExchanging
    ) async -> AuthCallbackOutcome {
        do {
            if let session = try await exchanger.exchangeCode(code: code, codeVerifier: codeVerifier) {
                try await onSessionEstablished(session)
                return .authenticated(session)
            }
            let message = "Unable to complete sign-in with the authorization callback."
            authErrorMessage = message
            return .error(code: "exchange_failed", description: message)
        } catch {
            let message = error.localizedDescription
            authErrorMessage = message
            return .error(code: "exchange_failed", description: message)
        }
    }

    func recordCompletedCode(_ code: String, outcome: AuthCallbackOutcome) {
        if completedCodeOutcomes[code] == nil {
            completedCodeOrder.append(code)
        }
        completedCodeOutcomes[code] = outcome
        while completedCodeOrder.count > Self.maxRecordedAuthCodes {
            let oldest = completedCodeOrder.removeFirst()
            completedCodeOutcomes.removeValue(forKey: oldest)
        }
    }
}

/// System browser OAuth PKCE launcher using ASWebAuthenticationSession (never WKWebView).
@MainActor
public final class WebAuthSessionLauncher: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var activeSession: ASWebAuthenticationSession?

    public override init() {
        super.init()
    }

    public func start(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: callbackScheme
            ) { [weak self] callbackURL, error in
                Task { @MainActor in
                    self?.activeSession = nil
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let callbackURL {
                        continuation.resume(returning: callbackURL)
                    } else {
                        continuation.resume(throwing: CancellationError())
                    }
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.activeSession = session
            session.start()
        }
    }

    public func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        #if canImport(UIKit)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow) {
            return keyWindow
        }
        if let firstScene = scenes.first {
            return UIWindow(windowScene: firstScene)
        }
        #endif
        return ASPresentationAnchor()
    }
}
