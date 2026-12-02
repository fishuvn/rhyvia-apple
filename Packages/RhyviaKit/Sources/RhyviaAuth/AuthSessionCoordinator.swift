import AuthenticationServices
import Foundation
import Observation
import RhyviaCore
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
    private let clock: @Sendable () -> TimeInterval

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
        clock: @escaping @Sendable () -> TimeInterval = { Date().timeIntervalSince1970 }
    ) {
        self.tokenStore = tokenStore
        self.refresher = refresher
        self.codeExchanger = codeExchanger
        self.cacheWiper = cacheWiper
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
        try await tokenStore.savePendingPKCE(state: pair.state, codeVerifier: pair.codeVerifier)
        return pair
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
            return await completeAuthorizationCode(code: code, callbackState: callbackState)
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

    private func completeAuthorizationCode(
        code: String,
        callbackState: String?
    ) async -> AuthCallbackOutcome {
        let codeVerifier: String?
        if let callbackState {
            codeVerifier = await tokenStore.consumePendingPKCE(state: callbackState)
        } else {
            codeVerifier = nil
        }

        guard let codeExchanger else {
            let message = "OAuth sign-in exchange is not configured in this build."
            authErrorMessage = message
            return .error(code: "exchange_unavailable", description: message)
        }

        do {
            if let session = try await codeExchanger.exchangeCode(code: code, codeVerifier: codeVerifier) {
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
