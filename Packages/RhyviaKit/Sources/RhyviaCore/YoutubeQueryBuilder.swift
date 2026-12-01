import Foundation

/// Platform-independent YouTube gameplay search query builder, curated URL sanitizer,
/// and chart level parser matching maimap/lib/songs/youtube.ts byte-for-byte.
public enum YoutubeQueryBuilder {
    private static let allowedYoutubeHosts: Set<String> = [
        "www.youtube.com",
        "youtube.com",
        "m.youtube.com",
        "youtu.be",
    ]
    private static let maxTimestampSeconds = 86_400 * 7
    private static let maxLevelValue = 99.9
    private static let hexDigits: [UInt8] = Array("0123456789ABCDEF".utf8)

    public static func buildGameplaySearchURL(
        gameName: String,
        title: String,
        difficulty: String? = nil,
        chartType: String? = nil
    ) -> String {
        let parts = [gameName, title, difficulty ?? "", chartType ?? "", "gameplay"]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let query = parts.joined(separator: " ")
        return "https://www.youtube.com/results?search_query=\(encodeFormURLComponent(query))"
    }

    public static func sanitizeCuratedYoutubeURL(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              components.port == nil,
              components.user == nil,
              components.password == nil,
              let host = components.host?.lowercased(),
              allowedYoutubeHosts.contains(host) else {
            return nil
        }

        let queryItems = components.queryItems ?? []
        guard let videoID = extractVideoID(host: host, path: components.path, queryItems: queryItems) else {
            return nil
        }

        if let rawTimestamp = queryItems.first(where: { $0.name == "t" })?.value,
           rawTimestamp.range(of: "^\\d+$", options: .regularExpression) != nil,
           let seconds = Int(rawTimestamp),
           seconds >= 0,
           seconds <= maxTimestampSeconds {
            return "https://www.youtube.com/watch?v=\(videoID)&t=\(seconds)"
        }

        return "https://www.youtube.com/watch?v=\(videoID)"
    }

    public static func parseLevelValue(_ levelDisplay: String?) -> Double? {
        guard let trimmed = levelDisplay?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }

        if trimmed.range(of: "^\\d{1,2}\\.\\d$", options: .regularExpression) != nil,
           let parsed = Double(trimmed),
           parsed >= 0,
           parsed <= maxLevelValue {
            return parsed
        }

        if trimmed.range(of: "^\\d{1,2}\\+$", options: .regularExpression) != nil,
           let base = Int(trimmed.dropLast()) {
            let value = ((Double(base) + 0.7) * 10.0).rounded() / 10.0
            return (value >= 0 && value <= maxLevelValue) ? value : nil
        }

        if trimmed.range(of: "^\\d{1,2}$", options: .regularExpression) != nil,
           let parsed = Double(trimmed),
           parsed >= 0,
           parsed <= maxLevelValue {
            return parsed
        }

        return nil
    }

    /// Exact WHATWG application/x-www-form-urlencoded byte serializer matching JS `URLSearchParams`.
    static func encodeFormURLComponent(_ input: String) -> String {
        var output: [UInt8] = []
        output.reserveCapacity(input.utf8.count * 2)
        for byte in input.utf8 {
            if byte == 0x20 {
                output.append(0x2B) // '+'
            } else if isFormURLUnreserved(byte) {
                output.append(byte)
            } else {
                output.append(0x25) // '%'
                output.append(hexDigits[Int(byte >> 4)])
                output.append(hexDigits[Int(byte & 0x0F)])
            }
        }
        return String(bytes: output, encoding: .utf8) ?? ""
    }

    private static func isFormURLUnreserved(_ byte: UInt8) -> Bool {
        (byte >= 0x41 && byte <= 0x5A) // A-Z
            || (byte >= 0x61 && byte <= 0x7A) // a-z
            || (byte >= 0x30 && byte <= 0x39) // 0-9
            || byte == 0x2A // *
            || byte == 0x2D // -
            || byte == 0x2E // .
            || byte == 0x5F // _
    }

    private static func extractVideoID(
        host: String,
        path: String,
        queryItems: [URLQueryItem]
    ) -> String? {
        if host == "youtu.be" {
            let candidate = String(path.dropFirst())
            return isValidVideoID(candidate) ? candidate : nil
        }
        if path == "/watch" {
            guard let candidate = queryItems.first(where: { $0.name == "v" })?.value,
                  isValidVideoID(candidate) else {
                return nil
            }
            return candidate
        }
        let segments = path.split(separator: "/").map(String.init)
        if segments.count == 2,
           ["shorts", "live", "embed"].contains(segments[0]),
           isValidVideoID(segments[1]) {
            return segments[1]
        }
        return nil
    }

    private static func isValidVideoID(_ value: String) -> Bool {
        value.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil
    }
}
