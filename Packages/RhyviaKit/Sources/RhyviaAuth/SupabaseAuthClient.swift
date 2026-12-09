import Foundation
import RhyviaCore
import RhyviaNetworking

/// Lightweight Supabase GoTrue token refresher, PKCE code exchanger, and scoped logout client.
/// Returns `.transientOrAmbiguousFailure` / `nil` safely when Supabase is unconfigured.
public struct SupabaseAuthClient: AuthTokenRefresher, AuthCodeExchanging, AuthSessionRevoking, Sendable {
    private static let invalidSessionHTTPStatuses: Set<Int> = [400, 401, 403]
    private static let documentedInvalidSessionCodes: Set<String> = [
        "refresh_token_not_found",
        "refresh_token_already_used",
        "session_not_found",
        "session_expired",
        "user_not_found",
        "user_banned",
    ]

    private let loader: any HTTPDataLoader
    private let environment: RhyviaEnvironment
    private let appVersion: String
    private let clock: @Sendable () -> TimeInterval

    public init(
        loader: any HTTPDataLoader = URLSession.shared,
        environment: RhyviaEnvironment,
        appVersion: String = RhyviaAppVersion.fallbackMarketingVersion,
        clock: @escaping @Sendable () -> TimeInterval = { Date().timeIntervalSince1970 }
    ) {
        self.loader = loader
        self.environment = environment
        self.appVersion = appVersion
        self.clock = clock
    }

    public func refresh(refreshToken: String) async throws -> StoredAuthSession? {
        if case .refreshed(let session) = await refreshDetailed(refreshToken: refreshToken) {
            return session
        }
        return nil
    }

    public func refreshDetailed(refreshToken: String) async -> TokenRefreshResult {
        let cleanToken = refreshToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty,
              let url = environment.supabaseAuthTokenURL(grantType: "refresh_token") else {
            return .transientOrAmbiguousFailure("Supabase auth is not configured.")
        }
        guard let body = try? JSONEncoder().encode(RefreshTokenPayload(refreshToken: cleanToken)) else {
            return .transientOrAmbiguousFailure("Could not encode refresh request.")
        }
        return await performRefreshRequest(url: url, body: body)
    }

    public func exchangeCode(code: String, codeVerifier: String?) async throws -> StoredAuthSession? {
        let cleanCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanCode.isEmpty,
              let url = environment.supabaseAuthTokenURL(grantType: "pkce") else {
            return nil
        }
        let payload = PKCEExchangePayload(authCode: cleanCode, codeVerifier: codeVerifier)
        let body = try JSONEncoder().encode(payload)
        return try await performTokenExchange(url: url, body: body)
    }

    public func revokeCurrentSession(accessToken: String) async -> Bool {
        let cleanToken = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty,
              let url = environment.supabaseAuthLogoutURL(scope: "local") else {
            return false
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 5
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue(environment.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(cleanToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ios", forHTTPHeaderField: "X-Rhyvia-Platform")
        request.setValue(appVersion, forHTTPHeaderField: "X-Rhyvia-App-Version")
        do {
            let (_, response) = try await loader.data(for: request)
            guard let http = response as? HTTPURLResponse else { return false }
            return (200..<300).contains(http.statusCode)
        } catch {
            return false
        }
    }

    private func performRefreshRequest(url: URL, body: Data) async -> TokenRefreshResult {
        let request = makeTokenRequest(url: url, body: body)
        do {
            let (data, response) = try await loader.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .transientOrAmbiguousFailure("Non-HTTP response from auth server.")
            }
            if (200..<300).contains(http.statusCode) {
                guard let session = decodeSession(from: data) else {
                    return .transientOrAmbiguousFailure("Malformed token refresh payload.")
                }
                return .refreshed(session)
            }
            let errDTO = try? JSONDecoder().decode(SupabaseAuthErrorDTO.self, from: data)
            let code = errDTO?.errorCode?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            let message = errDTO?.resolvedMessage ?? "Token refresh failed with HTTP \(http.statusCode)."
            if Self.invalidSessionHTTPStatuses.contains(http.statusCode),
               Self.documentedInvalidSessionCodes.contains(code) {
                return .invalidSession(errorCode: code, message: message)
            }
            return .transientOrAmbiguousFailure(message)
        } catch {
            return .transientOrAmbiguousFailure(error.localizedDescription)
        }
    }

    private func performTokenExchange(url: URL, body: Data) async throws -> StoredAuthSession? {
        let request = makeTokenRequest(url: url, body: body)
        let (data, response) = try await loader.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            return nil
        }
        return decodeSession(from: data)
    }

    private func makeTokenRequest(url: URL, body: Data) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue(environment.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ios", forHTTPHeaderField: "X-Rhyvia-Platform")
        request.setValue(appVersion, forHTTPHeaderField: "X-Rhyvia-App-Version")
        request.httpBody = body
        return request
    }

    private func decodeSession(from data: Data) -> StoredAuthSession? {
        guard let dto = try? JSONDecoder().decode(SupabaseTokenResponseDTO.self, from: data),
              !dto.accessToken.isEmpty,
              !dto.refreshToken.isEmpty,
              !dto.user.id.isEmpty else {
            return nil
        }
        let expiresAt = dto.expiresAt ?? (clock() + TimeInterval(dto.expiresIn ?? 3600))
        return StoredAuthSession(
            userID: dto.user.id,
            accessToken: dto.accessToken,
            refreshToken: dto.refreshToken,
            expiresAtEpochSec: expiresAt,
            email: dto.user.email
        )
    }
}

private struct SupabaseAuthErrorDTO: Decodable {
    let errorCode: String?
    let msg: String?
    let errorDescription: String?
    let message: String?

    enum CodingKeys: String, CodingKey {
        case errorCode = "error_code"
        case msg
        case errorDescription = "error_description"
        case message
    }

    var resolvedMessage: String? {
        [msg, errorDescription, message]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
    }
}

private struct RefreshTokenPayload: Encodable {
    let refreshToken: String

    enum CodingKeys: String, CodingKey {
        case refreshToken = "refresh_token"
    }
}

private struct PKCEExchangePayload: Encodable {
    let authCode: String
    let codeVerifier: String?

    enum CodingKeys: String, CodingKey {
        case authCode = "auth_code"
        case codeVerifier = "code_verifier"
    }
}

private struct SupabaseTokenResponseDTO: Decodable {
    struct UserDTO: Decodable {
        let id: String
        let email: String?
    }

    let accessToken: String
    let refreshToken: String
    let expiresAt: TimeInterval?
    let expiresIn: Int?
    let user: UserDTO

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresAt = "expires_at"
        case expiresIn = "expires_in"
        case user
    }
}
