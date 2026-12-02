import Foundation
import RhyviaCore

public struct PostgrestErrorEnvelope: Codable, Equatable, Sendable {
    public let code: String?
    public let message: String?
    public let details: String?
    public let hint: String?
    public let error: String?
}

/// Maps Supabase PostgREST / PostgreSQL SQLSTATE errors into canonical `AppError` values.
/// Parity-tested against `m4-deeplink-and-error-golden.v1.json`.
public enum SupabaseErrorMapper {
    private static let cooldownRetrySeconds = 900

    public static func mapError(
        httpStatus: Int,
        data: Data,
        fallbackLabel: String,
        retryAfterSeconds: Int? = nil
    ) -> AppError {
        let envelope = try? JSONDecoder().decode(PostgrestErrorEnvelope.self, from: data)
        return mapStructured(
            httpStatus: httpStatus,
            pgCode: envelope?.code,
            rawMessage: envelope?.message ?? envelope?.error,
            fallbackLabel: fallbackLabel,
            retryAfterSeconds: retryAfterSeconds
        )
    }

    public static func mapStructured(
        httpStatus: Int,
        pgCode: String?,
        rawMessage: String?,
        fallbackLabel: String,
        retryAfterSeconds: Int? = nil
    ) -> AppError {
        let msg = rawMessage?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let upper = msg.uppercased()
        if let domain = mapDomainSignal(pgCode: pgCode, upperMessage: upper, retryAfterSeconds: retryAfterSeconds) {
            return domain
        }
        return mapHTTPFallback(
            httpStatus: httpStatus,
            message: msg,
            fallbackLabel: fallbackLabel,
            retryAfterSeconds: retryAfterSeconds
        )
    }

    private static func mapDomainSignal(
        pgCode: String?,
        upperMessage: String,
        retryAfterSeconds: Int?
    ) -> AppError? {
        mapAuthAndRateSignal(upperMessage: upperMessage, retryAfterSeconds: retryAfterSeconds)
            ?? mapConstraintAndAccessSignal(pgCode: pgCode, upperMessage: upperMessage)
    }

    private static func mapAuthAndRateSignal(
        upperMessage: String,
        retryAfterSeconds: Int?
    ) -> AppError? {
        if upperMessage.contains("UNAUTHENTICATED") {
            return AppError(code: .unauthenticated, message: "Sign in to continue.", retryable: false)
        }
        if upperMessage.contains("SUSPENDED") {
            return AppError(
                code: .suspended,
                message: "Your account is currently suspended from community writes.",
                retryable: false
            )
        }
        if upperMessage.contains("COOLDOWN_ACTIVE") {
            return AppError(
                code: .rateLimited,
                message: "You recently confirmed this cabinet. Please wait 15 minutes before confirming again.",
                retryable: false,
                retryAfterSeconds: cooldownRetrySeconds
            )
        }
        if upperMessage.contains("RATE_LIMITED") {
            return AppError(
                code: .rateLimited,
                message: "Too many requests. Please wait a moment and try again.",
                retryable: true,
                retryAfterSeconds: retryAfterSeconds ?? 60
            )
        }
        if upperMessage.contains("UPLOAD_EXPIRED") {
            return AppError(
                code: .uploadExpired,
                message: "Upload authorization has expired. Request a new upload authorization.",
                retryable: true
            )
        }
        return nil
    }

    private static func mapConstraintAndAccessSignal(
        pgCode: String?,
        upperMessage: String
    ) -> AppError? {
        if pgCode == "23505" {
            return AppError(code: .conflict, message: "This submission was already received.", retryable: false)
        }
        if upperMessage.contains("STALE_REVISION") {
            let msg = "Venue changed since this request was submitted. Review latest state or Force Apply."
            return AppError(code: .conflict, message: msg, retryable: false)
        }
        if upperMessage.contains("ALREADY_REVIEWED") {
            let msg = "This item has already been reviewed by another moderator."
            return AppError(code: .conflict, message: msg, retryable: false)
        }
        if pgCode == "42501" || upperMessage.contains("FORBIDDEN") || upperMessage.contains("CANNOT_BAN_SELF") {
            return AppError(code: .forbidden, message: "You do not have permission for this action.", retryable: false)
        }
        let isValidation = upperMessage.contains("REVIEW_NOTE_REQUIRED")
            || upperMessage.contains("CABINET_VENUE_MISMATCH")
            || upperMessage.contains("VALIDATION_ERROR")
            || pgCode == "23514"
            || pgCode == "22P02"
        if isValidation {
            let msg = "Check the submitted fields and try again."
            return AppError(code: .validationError, message: msg, retryable: false)
        }
        if pgCode?.uppercased() == "UPLOAD_EXPIRED" {
            let msg = "Upload authorization has expired. Request a new upload authorization."
            return AppError(code: .uploadExpired, message: msg, retryable: true)
        }
        if upperMessage.contains("NOT_FOUND") {
            return AppError(code: .notFound, message: "The requested record could not be found.", retryable: false)
        }
        return nil
    }

    private static func mapHTTPFallback(
        httpStatus: Int,
        message: String,
        fallbackLabel: String,
        retryAfterSeconds: Int?
    ) -> AppError {
        switch httpStatus {
        case 401:
            return AppError(
                code: .unauthenticated,
                message: "Your session expired. Sign in again to continue.",
                retryable: false
            )
        case 403:
            return AppError(code: .forbidden, message: "You do not have permission for this action.", retryable: false)
        case 404:
            let notFoundMsg = "Could not find the requested \(fallbackLabel)."
            return AppError(code: .notFound, message: notFoundMsg, retryable: false)
        case 409:
            return AppError(code: .conflict, message: "This submission was already received.", retryable: false)
        case 410:
            let expiredMsg = "Upload authorization has expired. Request a new upload authorization."
            return AppError(code: .uploadExpired, message: message.isEmpty ? expiredMsg : message, retryable: true)
        case 429:
            return AppError(
                code: .rateLimited,
                message: "Too many requests. Please wait before trying again.",
                retryable: true,
                retryAfterSeconds: retryAfterSeconds ?? 60
            )
        case 400...499:
            let fallback = "Unable to process \(fallbackLabel)."
            return AppError(code: .validationError, message: message.isEmpty ? fallback : message, retryable: false)
        default:
            let unavailableMsg = "Service temporarily unavailable while updating \(fallbackLabel)."
            return AppError(code: .unavailable, message: unavailableMsg, retryable: true)
        }
    }
}
