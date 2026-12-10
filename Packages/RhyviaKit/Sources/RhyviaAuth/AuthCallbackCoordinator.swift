import Foundation
import RhyviaCore
import RhyviaNetworking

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

extension AuthSessionCoordinator {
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

    private func executeAuthorizationCodeExchange(
        code: String,
        callbackState: String?,
        callbackURL: URL
    ) async -> AuthCallbackOutcome {
        if let rejection = validateCallbackEnvelope(callbackState: callbackState, callbackURL: callbackURL) {
            if case .error(_, let description) = rejection {
                authErrorMessage = description
            }
            return rejection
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

    private func validateCallbackEnvelope(
        callbackState: String?,
        callbackURL: URL
    ) -> AuthCallbackOutcome? {
        if let callbackState, callbackState.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .error(
                code: "invalid_state",
                description: "Sign-in state expired or did not match. Please start sign-in again."
            )
        }
        if callbackState == nil {
            guard let environment, AuthCallbackParser.isExactCallback(callbackURL, for: environment) else {
                return .error(
                    code: "invalid_callback",
                    description: "Sign-in callback did not match this build environment."
                )
            }
        } else if let environment, !AuthCallbackParser.isExactCallback(callbackURL, for: environment) {
            return .error(
                code: "invalid_callback",
                description: "Sign-in callback did not match this build environment."
            )
        }
        return nil
    }

    private func runCodeExchange(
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

    private func recordCompletedCode(_ code: String, outcome: AuthCallbackOutcome) {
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
