import Foundation
import RhyviaCore
import RhyviaNetworking

/// Lightweight Supabase GoTrue token refresher & PKCE code exchanger backed by `HTTPDataLoader`.
/// Returns `nil` safely when Supabase is unconfigured so unsigned/dev builds boot cleanly.
public struct SupabaseAuthClient: AuthTokenRefresher, AuthCodeExchanging, Sendable {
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
        let cleanToken = refreshToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty,
              let url = environment.supabaseAuthTokenURL(grantType: "refresh_token") else {
            return nil
        }
        let body = try JSONEncoder().encode(RefreshTokenPayload(refreshToken: cleanToken))
        return try await performTokenExchange(url: url, body: body)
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

    private func performTokenExchange(url: URL, body: Data) async throws -> StoredAuthSession? {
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

        let (data, response) = try await loader.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let dto = try? JSONDecoder().decode(SupabaseTokenResponseDTO.self, from: data),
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
