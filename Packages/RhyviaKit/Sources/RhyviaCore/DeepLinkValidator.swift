import Foundation

public enum RhyviaDeepLink: Equatable, Sendable {
    case venueDetail(slug: String)
    case map
    case songs
    case forumThread(threadID: String, postID: String?)
    case profile(tab: String?)
}

/// Strict allowlist validator for notification `deep_link_path` values.
/// Parity-matched with Android `DeepLinkValidator` and backend `SAFE_DEEP_LINK_PATH_RE`.
public enum DeepLinkValidator {
    private static let maxPathLength = 256
    private static let allowedProfileTabs: Set<String> = ["contributions", "security", "notifications"]
    public static let allowedUniversalLinkHosts: Set<String> = [
        "rhyvia.app",
        "www.rhyvia.app",
        "staging.rhyvia.app",
        "rhyvia-staging.vercel.app"
    ]

    /// Validates an incoming HTTPS Universal Link URL for canonical RHYVIA hosts and routes
    /// its path/query through the strict allowlist parser. Rejects external, cleartext, or
    /// malformed URLs.
    public static func parse(url: URL) -> RhyviaDeepLink? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "https",
              let host = components.host?.lowercased(),
              allowedUniversalLinkHosts.contains(host),
              components.user == nil,
              components.password == nil,
              components.port == nil else {
            return nil
        }
        let encodedPath = components.percentEncodedPath
        let loweredPath = encodedPath.lowercased()
        guard !encodedPath.isEmpty,
              !encodedPath.contains(".."),
              !encodedPath.contains("//"),
              !loweredPath.contains("%2e"),
              !loweredPath.contains("%2f") else {
            return nil
        }
        var rawPath = encodedPath
        if rawPath.count > 1, rawPath.hasSuffix("/") {
            rawPath.removeLast()
        }
        if let query = components.percentEncodedQuery, !query.isEmpty {
            rawPath += "?\(query)"
        }
        return parse(rawPath)
    }

    public static func parse(_ rawPath: String?) -> RhyviaDeepLink? {
        guard let clean = rawPath?.trimmingCharacters(in: .whitespacesAndNewlines),
              (1...maxPathLength).contains(clean.count),
              clean.hasPrefix("/"),
              !clean.hasPrefix("//"),
              !clean.contains(".."),
              isSafePathCharset(clean) else {
            return nil
        }

        let parts = clean.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let pathPart = String(parts[0])
        let queryPart = parts.count > 1 ? String(parts[1]) : nil
        let params = parseQueryParams(queryPart)

        if pathPart == "/map" && params.isEmpty {
            return .map
        }
        if pathPart == "/songs" && params.isEmpty {
            return .songs
        }
        if pathPart == "/profile" {
            return parseProfile(params)
        }
        if pathPart.hasPrefix("/venues/") && params.isEmpty {
            let slug = String(pathPart.dropFirst("/venues/".count))
            guard !slug.contains("/"), VenueSlugValidator.isValid(slug) else { return nil }
            return .venueDetail(slug: slug)
        }
        if pathPart.hasPrefix("/forum/") {
            let threadID = String(pathPart.dropFirst("/forum/".count))
            return parseForum(threadID: threadID, params: params)
        }
        return nil
    }

    private static func parseForum(threadID: String, params: [String: String]) -> RhyviaDeepLink? {
        guard !threadID.contains("/"), UUIDValidator.isValid(threadID) else { return nil }
        let extraKeys = Set(params.keys).subtracting(["post"])
        guard extraKeys.isEmpty else { return nil }
        if let postID = params["post"], !UUIDValidator.isValid(postID) {
            return nil
        }
        return .forumThread(threadID: threadID, postID: params["post"])
    }

    private static func parseProfile(_ params: [String: String]) -> RhyviaDeepLink? {
        let extraKeys = Set(params.keys).subtracting(["tab"])
        guard extraKeys.isEmpty else { return nil }
        if let tab = params["tab"], !allowedProfileTabs.contains(tab) {
            return nil
        }
        return .profile(tab: params["tab"])
    }

    private static func parseQueryParams(_ query: String?) -> [String: String] {
        guard let query, !query.isEmpty else { return [:] }
        var result: [String: String] = [:]
        for pair in query.split(separator: "&") {
            let pieces = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pieces.count == 2, !pieces[0].isEmpty, !pieces[1].isEmpty else { continue }
            result[String(pieces[0])] = String(pieces[1])
        }
        return result
    }

    private static func isSafePathCharset(_ value: String) -> Bool {
        let allowed = CharacterSet(
            charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/_?=&%-"
        )
        return value.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
}
