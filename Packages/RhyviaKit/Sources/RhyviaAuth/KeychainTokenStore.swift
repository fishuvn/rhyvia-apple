import CryptoKit
import Foundation
import Security

public struct StoredAuthSession: Codable, Equatable, Sendable {
    public let userID: String
    public let accessToken: String
    public let refreshToken: String
    public let expiresAtEpochSec: TimeInterval
    public let email: String?

    public init(
        userID: String,
        accessToken: String,
        refreshToken: String,
        expiresAtEpochSec: TimeInterval,
        email: String? = nil
    ) {
        self.userID = userID
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAtEpochSec = expiresAtEpochSec
        self.email = email
    }

    public func isExpired(nowEpochSec: TimeInterval, skewSeconds: TimeInterval = 60) -> Bool {
        nowEpochSec + skewSeconds >= expiresAtEpochSec
    }
}

public protocol AuthTokenStore: Sendable {
    func readSession() async -> StoredAuthSession?
    func writeSession(_ session: StoredAuthSession) async throws
    func savePendingPKCE(state: String, codeVerifier: String) async throws
    func consumePendingPKCE(state: String) async -> String?
    func clearAll() async
}

public enum KeychainStoreError: Error, Sendable {
    case encodingFailed
    case osStatus(OSStatus)
}

/// Device-only Apple Keychain store (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).
/// Never writes tokens to UserDefaults or iCloud Keychain sync.
public actor KeychainTokenStore: AuthTokenStore {
    private let service: String
    private let sessionAccount = "rhyvia.auth.session.v1"
    private let pkceAccount = "rhyvia.auth.pkce.v1"

    public init(service: String = "app.rhyvia.apple.auth") {
        self.service = service
    }

    public func readSession() async -> StoredAuthSession? {
        guard let data = readRaw(account: sessionAccount) else { return nil }
        return try? JSONDecoder().decode(StoredAuthSession.self, from: data)
    }

    public func writeSession(_ session: StoredAuthSession) async throws {
        let data = try JSONEncoder().encode(session)
        try writeRaw(data, account: sessionAccount)
    }

    public func savePendingPKCE(state: String, codeVerifier: String) async throws {
        guard let data = "\(state):\(codeVerifier)".data(using: .utf8) else {
            throw KeychainStoreError.encodingFailed
        }
        try writeRaw(data, account: pkceAccount)
    }

    public func consumePendingPKCE(state: String) async -> String? {
        defer { deleteRaw(account: pkceAccount) }
        guard let data = readRaw(account: pkceAccount),
              let text = String(data: data, encoding: .utf8),
              let separator = text.firstIndex(of: ":") else {
            return nil
        }
        let storedState = String(text[..<separator])
        guard storedState == state else { return nil }
        return String(text[text.index(after: separator)...])
    }

    public func clearAll() async {
        deleteRaw(account: sessionAccount)
        deleteRaw(account: pkceAccount)
    }

    private func readRaw(account: String) -> Data? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    private func writeRaw(_ data: Data, account: String) throws {
        deleteRaw(account: account)
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainStoreError.osStatus(status)
        }
    }

    private func deleteRaw(account: String) {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

public struct PKCEPair: Equatable, Sendable {
    public let state: String
    public let codeVerifier: String
    public let codeChallenge: String
}

public enum PKCEHelper {
    public static func generate() -> PKCEPair {
        let verifier = randomBase64URL(byteCount: 48)
        let state = randomBase64URL(byteCount: 24)
        let challenge = sha256Base64URL(verifier)
        return PKCEPair(state: state, codeVerifier: verifier, codeChallenge: challenge)
    }

    public static func sha256Base64URL(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return base64URL(Data(digest))
    }

    private static func randomBase64URL(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

public enum AuthCallbackResult: Equatable, Sendable {
    case authorizationCode(code: String, state: String?)
    case passwordRecovery(code: String)
    case error(code: String, description: String?)
    case ignored
}

public enum AuthCallbackParser {
    private static let allowedHTTPSHosts: Set<String> = ["rhyvia.app", "staging.rhyvia.app"]
    private static let allowedCustomSchemes: Set<String> = ["rhyvia", "rhyvia-staging", "rhyvia-dev"]

    public static func parse(_ url: URL) -> AuthCallbackResult {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased() else {
            return .ignored
        }
        let host = components.host?.lowercased() ?? ""
        let isTrustedHTTPS = scheme == "https" && allowedHTTPSHosts.contains(host)
        let isTrustedCustom = allowedCustomSchemes.contains(scheme) && host == "auth"
        guard isTrustedHTTPS || isTrustedCustom else { return .ignored }

        let normalizedPath = isTrustedCustom ? "/auth\(components.path)" : components.path
        let query = Dictionary(
            (components.queryItems ?? []).compactMap { item -> (String, String)? in
                guard let value = item.value else { return nil }
                return (item.name, value)
            },
            uniquingKeysWith: { _, latest in latest }
        )

        if let errorCode = query["error"], !errorCode.isEmpty {
            return .error(code: errorCode, description: query["error_description"])
        }
        guard let code = query["code"], !code.isEmpty else { return .ignored }
        if normalizedPath.hasPrefix("/auth/reset-password") || query["type"] == "recovery" {
            return .passwordRecovery(code: code)
        }
        if normalizedPath.hasPrefix("/auth/callback") {
            return .authorizationCode(code: code, state: query["state"])
        }
        return .ignored
    }
}
