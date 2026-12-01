import AuthenticationServices
import Foundation
import Observation
#if canImport(UIKit)
import UIKit
#endif

public enum AuthState: Equatable, Sendable {
    case loading
    case guest
    case authenticated(StoredAuthSession)
}

public protocol AuthTokenRefresher: Sendable {
    func refresh(refreshToken: String) async throws -> StoredAuthSession?
}

public protocol AccountCacheWiper: Sendable {
    func wipeAccountScopedCaches() async
}

@MainActor
@Observable
public final class AuthSessionCoordinator {
    public private(set) var state: AuthState = .loading

    private let tokenStore: any AuthTokenStore
    private let refresher: any AuthTokenRefresher
    private let cacheWiper: any AccountCacheWiper
    private let clock: @Sendable () -> TimeInterval

    public init(
        tokenStore: any AuthTokenStore,
        refresher: any AuthTokenRefresher,
        cacheWiper: any AccountCacheWiper,
        clock: @escaping @Sendable () -> TimeInterval = { Date().timeIntervalSince1970 }
    ) {
        self.tokenStore = tokenStore
        self.refresher = refresher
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
        state = .authenticated(session)
    }

    public func signOutLocally() async {
        await tokenStore.clearAll()
        await cacheWiper.wipeAccountScopedCaches()
        state = .guest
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
