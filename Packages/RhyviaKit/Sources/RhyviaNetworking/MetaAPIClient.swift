import Foundation
import RhyviaCore

public struct RhyviaEnvironment: Equatable, Sendable {
    public let name: String
    public let webOrigin: String
    public let supabaseURL: String
    public let supabaseAnonKey: String
    public let oauthCallbackScheme: String
    public let supportURL: String
    public let supportEmail: String
    public let apnsEnvironment: PushEnvironment?
    public let isPushEntitled: Bool

    public init(
        name: String,
        webOrigin: String,
        supabaseURL: String,
        supabaseAnonKey: String,
        oauthCallbackScheme: String,
        supportURL: String = "",
        supportEmail: String = "",
        apnsEnvironment: PushEnvironment? = nil,
        isPushEntitled: Bool = false
    ) {
        self.name = name
        self.webOrigin = webOrigin
        self.supabaseURL = supabaseURL
        self.supabaseAnonKey = supabaseAnonKey
        self.oauthCallbackScheme = oauthCallbackScheme
        self.supportURL = supportURL
        self.supportEmail = supportEmail
        self.apnsEnvironment = apnsEnvironment
        self.isPushEntitled = isPushEntitled
    }

    public static func fromBundle(_ bundle: Bundle = .main) -> RhyviaEnvironment {
        let envName = stringValue(forKey: "RhyviaEnvironmentName", in: bundle) ?? "dev"
        let rawApns = stringValue(forKey: "RHYVIA_APNS_ENVIRONMENT", in: bundle)
        let explicitApns: PushEnvironment?
        if let rawApns, !rawApns.isEmpty, !rawApns.hasPrefix("$(") {
            explicitApns = PushEnvironment.resolve(configuredValue: rawApns, fallback: .sandbox)
        } else {
            explicitApns = nil
        }
        return RhyviaEnvironment(
            name: envName,
            webOrigin: stringValue(forKey: "RhyviaWebOrigin", in: bundle) ?? "https://rhyvia.fishu.io.vn",
            supabaseURL: stringValue(forKey: "RhyviaSupabaseURL", in: bundle) ?? "",
            supabaseAnonKey: stringValue(forKey: "RhyviaSupabaseAnonKey", in: bundle) ?? "",
            oauthCallbackScheme: stringValue(forKey: "RhyviaOAuthScheme", in: bundle) ?? "rhyvia",
            supportURL: stringValue(forKey: "RhyviaSupportURL", in: bundle) ?? "",
            supportEmail: stringValue(forKey: "RhyviaSupportEmail", in: bundle) ?? "",
            apnsEnvironment: explicitApns,
            isPushEntitled: parseBooleanFlag(bundle.object(forInfoDictionaryKey: "RHYVIA_PUSH_ENTITLED"))
        )
    }

    public static func parseBooleanFlag(_ rawValue: Any?) -> Bool {
        if let boolValue = rawValue as? Bool {
            return boolValue
        }
        guard let stringValue = rawValue as? String else { return false }
        switch stringValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "1", "true", "yes":
            return true
        default:
            return false
        }
    }

    private static func stringValue(forKey key: String, in bundle: Bundle) -> String? {
        guard let raw = bundle.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("$(") else { return nil }
        return trimmed
    }

    public var isSupabaseConfigured: Bool {
        supabaseURL.hasPrefix("https://") && !supabaseAnonKey.isEmpty
    }

    /// Push registration requires BOTH configured Supabase backend AND explicit `RHYVIA_PUSH_ENTITLED`
    /// build flag backed by a provisioned `aps-environment` entitlement (Gate E6).
    public var isAPNsRegistrationAvailable: Bool {
        isSupabaseConfigured && isPushEntitled
    }

    /// Resolves logical APNs environment (`sandbox` / `production`), preferring explicit
    /// `RHYVIA_APNS_ENVIRONMENT` so Staging Release builds register as `.sandbox`.
    public func resolvedPushEnvironment(fallback: PushEnvironment) -> PushEnvironment {
        if let apnsEnvironment {
            return apnsEnvironment
        }
        return PushEnvironment.resolve(configuredValue: name, fallback: fallback)
    }

    private var normalizedWebOrigin: String {
        webOrigin.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    public var privacyPolicyURL: URL? {
        URL(string: "\(normalizedWebOrigin)/privacy")
    }

    public var termsOfServiceURL: URL? {
        URL(string: "\(normalizedWebOrigin)/terms")
    }

    public var accountDeletionURL: URL? {
        URL(string: "\(normalizedWebOrigin)/account/delete")
    }

    public var validatedSupportURL: URL? {
        let clean = supportURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.hasPrefix("https://"), !Self.containsPlaceholder(clean) else { return nil }
        return URL(string: clean)
    }

    public var validatedSupportEmail: String? {
        let clean = supportEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.contains("@"), clean.contains("."), !clean.contains(" "),
              !Self.containsPlaceholder(clean) else {
            return nil
        }
        return clean
    }

    public var hasConfiguredSupport: Bool {
        validatedSupportURL != nil || validatedSupportEmail != nil
    }

    private static func containsPlaceholder(_ value: String) -> Bool {
        let lower = value.lowercased()
        let blocked = ["example.com", "example.org", "example.net", ".invalid", "placeholder", "replace_with"]
        return blocked.contains { lower.contains($0) }
    }

    public var metaEndpointURL: URL? {
        URL(string: "\(webOrigin.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/api/v1/meta")
    }

    public var songsEndpointURL: URL? {
        URL(string: "\(webOrigin.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/api/songs")
    }

    public var venuesBoundsEndpointURL: URL? {
        URL(string: "\(webOrigin.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/api/venues/bounds")
    }

    public var venuesNearbyEndpointURL: URL? {
        URL(string: "\(webOrigin.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/api/venues/nearby")
    }

    public func venueDetailEndpointURL(slug: String) -> URL? {
        guard VenueSlugValidator.isValid(slug) else { return nil }
        return URL(string: "\(normalizedWebOrigin)/api/venues/\(slug)")
    }

    public var mediaUploadAuthorizationsURL: URL? {
        guard !normalizedWebOrigin.isEmpty else { return nil }
        return URL(string: "\(normalizedWebOrigin)/api/v1/media/upload-authorizations")
    }

    public func mediaCompleteURL(mediaID: String) -> URL? {
        guard !normalizedWebOrigin.isEmpty, UUIDValidator.isValid(mediaID) else { return nil }
        return URL(string: "\(normalizedWebOrigin)/api/v1/media/\(mediaID)/complete")
    }

    public func mediaResolveURL(mediaID: String, variant: MediaImageVariant? = nil) -> URL? {
        guard !normalizedWebOrigin.isEmpty, UUIDValidator.isValid(mediaID) else { return nil }
        guard var components = URLComponents(string: "\(normalizedWebOrigin)/api/v1/media/\(mediaID)/url") else {
            return nil
        }
        if let variant {
            components.queryItems = [URLQueryItem(name: "variant", value: variant.rawValue)]
        }
        return components.url
    }

    public func mediaDeleteURL(mediaID: String) -> URL? {
        guard !normalizedWebOrigin.isEmpty, UUIDValidator.isValid(mediaID) else { return nil }
        return URL(string: "\(normalizedWebOrigin)/api/v1/media/\(mediaID)")
    }

    public var supabaseRestGamesURL: URL? {
        guard isSupabaseConfigured else { return nil }
        return URL(string: "\(supabaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/rest/v1/games")
    }

    public func supabaseRestTableURL(_ table: String) -> URL? {
        guard isSupabaseConfigured else { return nil }
        return URL(string: "\(supabaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/rest/v1/\(table)")
    }

    public func supabaseRPCURL(_ rpcName: String) -> URL? {
        guard isSupabaseConfigured else { return nil }
        return URL(
            string: "\(supabaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/rest/v1/rpc/\(rpcName)"
        )
    }

    public func supabaseFunctionURL(_ functionName: String) -> URL? {
        guard isSupabaseConfigured else { return nil }
        let base = supabaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(string: "\(base)/functions/v1/\(functionName)")
    }

    public func supabaseAuthTokenURL(grantType: String) -> URL? {
        guard isSupabaseConfigured else { return nil }
        let base = supabaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var components = URLComponents(string: "\(base)/auth/v1/token")
        components?.queryItems = [URLQueryItem(name: "grant_type", value: grantType)]
        return components?.url
    }
}

public enum OAuthProvider: String, CaseIterable, Identifiable, Sendable {
    case discord
    case google

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .discord: "Continue with Discord"
        case .google: "Continue with Google"
        }
    }
}

public extension RhyviaEnvironment {
    var oauthRedirectURL: String {
        "\(oauthCallbackScheme.trimmingCharacters(in: .whitespacesAndNewlines))://auth/callback"
    }

    func supabaseOAuthAuthorizeURL(provider: OAuthProvider, codeChallenge: String) -> URL? {
        let cleanChallenge = codeChallenge.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanScheme = oauthCallbackScheme.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSupabaseConfigured, !cleanChallenge.isEmpty, !cleanScheme.isEmpty else {
            return nil
        }
        let base = supabaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var components = URLComponents(string: "\(base)/auth/v1/authorize") else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "provider", value: provider.rawValue),
            URLQueryItem(name: "redirect_to", value: "\(cleanScheme)://auth/callback"),
            URLQueryItem(name: "code_challenge", value: cleanChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        return components.url
    }

    func supabaseAuthLogoutURL(scope: String = "local") -> URL? {
        guard isSupabaseConfigured else { return nil }
        let base = supabaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var components = URLComponents(string: "\(base)/auth/v1/logout")
        components?.queryItems = [URLQueryItem(name: "scope", value: scope)]
        return components?.url
    }
}

public protocol HTTPDataLoader: Sendable {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

extension URLSession: HTTPDataLoader {}

public struct MetaAPIClient: Sendable {
    private let loader: any HTTPDataLoader
    private let environment: RhyviaEnvironment
    private let appVersion: String
    private let decoder: JSONDecoder

    public init(
        loader: any HTTPDataLoader = URLSession.shared,
        environment: RhyviaEnvironment,
        appVersion: String
    ) {
        self.loader = loader
        self.environment = environment
        self.appVersion = appVersion
        self.decoder = JSONDecoder()
    }

    public func fetchMeta() async -> Result<MobileMetaResponse, AppError> {
        guard let url = environment.metaEndpointURL else {
            return .failure(AppError(code: .validationError, message: "Invalid meta endpoint URL."))
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue("ios", forHTTPHeaderField: "X-Rhyvia-Platform")
        request.setValue(appVersion, forHTTPHeaderField: "X-Rhyvia-App-Version")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await loader.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failure(AppError(code: .unavailable, message: "Unexpected non-HTTP response.", retryable: true))
            }
            guard (200..<300).contains(http.statusCode) else {
                return .failure(
                    AppError(
                        code: .unavailable,
                        message: "Compatibility check failed with HTTP \(http.statusCode).",
                        retryable: http.statusCode >= 500 || http.statusCode == 429
                    )
                )
            }
            let decoded = try decoder.decode(MobileMetaResponse.self, from: data)
            return .success(decoded)
        } catch let error as AppError {
            return .failure(error)
        } catch {
            return .failure(
                AppError(
                    code: .unavailable,
                    message: error.localizedDescription,
                    retryable: true
                )
            )
        }
    }
}
