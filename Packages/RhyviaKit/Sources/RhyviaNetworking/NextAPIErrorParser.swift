import Foundation

struct ParsedNextAPIError: Equatable, Sendable {
    let code: String?
    let message: String?
    let retryable: Bool?
}

/// Parses both flat RHYVIA API error envelopes (`{ code?, error?, message?, retryable? }`)
/// and nested Next.js maintenance-mode 503 envelopes
/// (`{ error: { code: "MAINTENANCE_MODE", message, retryable }, maintenance: { active, message } }`).
enum NextAPIErrorParser {
    private static let maxErrorMessageLength = 500

    static func parse(_ data: Data) -> ParsedNextAPIError? {
        guard let envelope = try? JSONDecoder().decode(RawNextAPIErrorEnvelope.self, from: data) else {
            return nil
        }
        let code = nonEmpty(envelope.code) ?? nonEmpty(envelope.error?.objectCode)
        let message = nonEmpty(envelope.error?.objectMessage)
            ?? nonEmpty(envelope.maintenance?.message)
            ?? nonEmpty(envelope.message)
            ?? nonEmpty(envelope.error?.stringValue)
        let retryable = envelope.error?.objectRetryable ?? envelope.retryable
        return ParsedNextAPIError(code: code, message: message, retryable: retryable)
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return String(trimmed.prefix(maxErrorMessageLength))
    }
}

private struct RawNextAPIErrorEnvelope: Decodable {
    let code: String?
    let error: ErrorFieldValue?
    let message: String?
    let retryable: Bool?
    let maintenance: MaintenancePayload?

    enum CodingKeys: String, CodingKey {
        case code, error, message, retryable, maintenance
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        code = try? container.decodeIfPresent(String.self, forKey: .code)
        error = try? container.decodeIfPresent(ErrorFieldValue.self, forKey: .error)
        message = try? container.decodeIfPresent(String.self, forKey: .message)
        retryable = try? container.decodeIfPresent(Bool.self, forKey: .retryable)
        maintenance = try? container.decodeIfPresent(MaintenancePayload.self, forKey: .maintenance)
    }
}

private struct MaintenancePayload: Decodable {
    let message: String?

    enum CodingKeys: String, CodingKey {
        case message
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        message = try? container.decodeIfPresent(String.self, forKey: .message)
    }
}

private struct NestedErrorObject: Decodable {
    let code: String?
    let message: String?
    let retryable: Bool?

    enum CodingKeys: String, CodingKey {
        case code, message, retryable
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        code = try? container.decodeIfPresent(String.self, forKey: .code)
        message = try? container.decodeIfPresent(String.self, forKey: .message)
        retryable = try? container.decodeIfPresent(Bool.self, forKey: .retryable)
    }
}

private enum ErrorFieldValue: Decodable {
    case string(String)
    case object(NestedErrorObject)

    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var objectCode: String? {
        if case .object(let nested) = self { return nested.code }
        return nil
    }

    var objectMessage: String? {
        if case .object(let nested) = self { return nested.message }
        return nil
    }

    var objectRetryable: Bool? {
        if case .object(let nested) = self { return nested.retryable }
        return nil
    }

    init(from decoder: any Decoder) throws {
        let single = try decoder.singleValueContainer()
        if let str = try? single.decode(String.self) {
            self = .string(str)
            return
        }
        self = .object(try single.decode(NestedErrorObject.self))
    }
}
