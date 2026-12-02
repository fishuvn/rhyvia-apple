import Foundation
import RhyviaCore

enum MediaAPIErrorMapper {
    static func mapPresignedPutError(http: HTTPURLResponse, data: Data) -> AppError {
        let rawBody = String(data: data, encoding: .utf8)?.lowercased() ?? ""
        if http.statusCode == 410 || (http.statusCode == 403 && rawBody.contains("expired")) {
            return AppError(
                code: .uploadExpired,
                message: "Upload authorization has expired. Request a new upload authorization.",
                retryable: true
            )
        }
        switch http.statusCode {
        case 400:
            return AppError(code: .validationError, message: "Storage rejected the uploaded bytes.", retryable: false)
        case 403:
            return AppError(code: .forbidden, message: "Storage upload authorization was rejected.", retryable: false)
        case 404:
            return AppError(code: .notFound, message: "Target storage bucket or key was not found.", retryable: false)
        case 429:
            return AppError(
                code: .rateLimited,
                message: "Storage rate limit reached. Try again soon.",
                retryable: true
            )
        default:
            return AppError(
                code: .unavailable,
                message: "Direct upload to storage failed (HTTP \(http.statusCode)).",
                retryable: http.statusCode >= 500
            )
        }
    }

    static func mapMediaAPIError(http: HTTPURLResponse, data: Data, resourceLabel: String) -> AppError {
        let retryHeader = http.value(forHTTPHeaderField: "Retry-After")
        let retryAfter = retryHeader.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        if let envelope = try? JSONDecoder().decode(MediaErrorEnvelope.self, from: data),
           let rawCode = envelope.code?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
           !rawCode.isEmpty {
            let message = envelope.error?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? envelope.message?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? "Media request failed (HTTP \(http.statusCode))."
            if rawCode == "UNCONFIGURED" {
                return AppError(code: .unavailable, message: message, retryable: envelope.retryable ?? false)
            }
            if let canonical = CanonicalErrorCode(rawValue: rawCode) {
                let defaultRetryable = canonical == .uploadExpired
                    || canonical == .rateLimited
                    || canonical == .unavailable
                return AppError(
                    code: canonical,
                    message: message,
                    retryable: envelope.retryable ?? defaultRetryable,
                    retryAfterSeconds: canonical == .rateLimited ? (retryAfter ?? 60) : nil
                )
            }
        }
        return SupabaseErrorMapper.mapError(
            httpStatus: http.statusCode,
            data: data,
            fallbackLabel: resourceLabel,
            retryAfterSeconds: retryAfter
        )
    }
}

private struct MediaErrorEnvelope: Decodable {
    let code: String?
    let error: String?
    let message: String?
    let retryable: Bool?
}
