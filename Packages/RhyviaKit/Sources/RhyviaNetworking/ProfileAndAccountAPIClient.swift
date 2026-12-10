import Foundation
import RhyviaCore

public protocol ProfileRemoteDataSource: Sendable {
    func fetchMyProfile(accessToken: String, userID: String) async -> Result<UserProfile, AppError>
    func updateMyProfile(
        accessToken: String,
        userID: String,
        draft: ProfileEditDraft
    ) async -> Result<UserProfile, AppError>
}

public protocol AccountLifecycleRemoteDataSource: Sendable {
    func deleteAccount(accessToken: String, confirmation: String) async -> Result<AccountDeletionResult, AppError>
}

public struct ProfileAndAccountAPIClient: ProfileRemoteDataSource, AccountLifecycleRemoteDataSource, Sendable {
    private static let profileSelect =
        "id,username,display_name,avatar_url,bio,home_country,role,is_banned,created_at,updated_at"

    private let loader: any HTTPDataLoader
    private let environment: RhyviaEnvironment
    private let appVersion: String

    public init(
        loader: any HTTPDataLoader = URLSession.shared,
        environment: RhyviaEnvironment,
        appVersion: String
    ) {
        self.loader = loader
        self.environment = environment
        self.appVersion = appVersion
    }

    public func fetchMyProfile(accessToken: String, userID: String) async -> Result<UserProfile, AppError> {
        guard UUIDValidator.isValid(userID) else {
            return .failure(AppError(code: .validationError, message: "Invalid user ID.", retryable: false))
        }
        guard let baseURL = environment.supabaseRestTableURL("profiles") else {
            return unconfiguredFailure()
        }
        var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        comps?.queryItems = [
            URLQueryItem(name: "select", value: Self.profileSelect),
            URLQueryItem(name: "id", value: "eq.\(userID)"),
            URLQueryItem(name: "limit", value: "1")
        ]
        guard let url = comps?.url else {
            return .failure(AppError(code: .validationError, message: "Invalid profile URL.", retryable: false))
        }
        var req = URLRequest(url: url)
        applyAuthHeaders(&req, accessToken: accessToken)
        return await execute(req, fallback: "profile") { data in
            if let profile = (try? JSONDecoder().decode([UserProfile].self, from: data))?.first {
                return .success(profile)
            }
            return .failure(AppError(code: .notFound, message: "Profile not found.", retryable: false))
        }
    }

    public func updateMyProfile(
        accessToken: String,
        userID: String,
        draft: ProfileEditDraft
    ) async -> Result<UserProfile, AppError> {
        if let err = draft.validate() {
            return .failure(AppError(code: .validationError, message: err, retryable: false))
        }
        guard UUIDValidator.isValid(userID) else {
            return .failure(AppError(code: .validationError, message: "Invalid user ID.", retryable: false))
        }
        guard let baseURL = environment.supabaseRestTableURL("profiles") else {
            return unconfiguredFailure()
        }
        var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        comps?.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(userID)"),
            URLQueryItem(name: "select", value: Self.profileSelect)
        ]
        guard let url = comps?.url else {
            return .failure(AppError(code: .validationError, message: "Invalid profile URL.", retryable: false))
        }
        let norm = draft.normalized()
        // Strictly excludes privileged fields (role, is_banned) enforced by RLS `profiles_update_own`.
        let payload = ProfileUpdatePayload(
            username: norm.username,
            displayName: norm.displayName.isEmpty ? nil : norm.displayName,
            bio: norm.bio.isEmpty ? nil : norm.bio,
            homeCountry: norm.homeCountry.isEmpty ? nil : norm.homeCountry
        )
        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        applyAuthHeaders(&req, accessToken: accessToken)
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONEncoder().encode(payload)
        return await execute(req, fallback: "update profile") { data in
            if let updated = (try? JSONDecoder().decode([UserProfile].self, from: data))?.first {
                return .success(updated)
            }
            return .failure(AppError(code: .forbidden, message: "Profile update was not permitted.", retryable: false))
        }
    }

    public func deleteAccount(
        accessToken: String,
        confirmation: String
    ) async -> Result<AccountDeletionResult, AppError> {
        guard AccountDeletionContract.isConfirmationValid(confirmation) else {
            return .failure(
                AppError(
                    code: .validationError,
                    message: "Type DELETE to confirm permanent account deletion.",
                    retryable: false
                )
            )
        }
        guard let url = environment.supabaseFunctionURL(AccountDeletionContract.edgeFunctionName) else {
            return unconfiguredFailure()
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        applyAuthHeaders(&req, accessToken: accessToken)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONEncoder().encode(
            AccountDeleteRequestPayload(confirmation: AccountDeletionContract.confirmationToken)
        )
        do {
            let (data, response) = try await loader.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                let err = AppError(code: .unavailable, message: "Could not reach deletion service.", retryable: true)
                return .failure(err)
            }
            if (200...299).contains(http.statusCode) {
                return Self.parseAccountDeleteSuccess(data)
            }
            let rawText = String(data: data, encoding: .utf8) ?? ""
            return .failure(Self.mapAccountDeleteError(httpStatus: http.statusCode, rawBody: rawText))
        } catch {
            let err = AppError(
                code: .unavailable,
                message: "Could not reach account deletion service.",
                retryable: true
            )
            return .failure(err)
        }
    }

    public static func mapAccountDeleteError(httpStatus: Int, rawBody: String) -> AppError {
        let parsed = try? JSONDecoder().decode(EdgeFunctionErrorDTO.self, from: Data(rawBody.utf8))
        let rawCode = parsed?.error ?? parsed?.code ?? ""
        let code = rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let trimmedMessage = parsed?.message?.trimmingCharacters(in: .whitespacesAndNewlines)
        let message = (trimmedMessage?.isEmpty == false) ? trimmedMessage : nil
        let serverRetryable = parsed?.retryable

        if let known = mapKnownAccountDeleteCode(
            code: code,
            message: message,
            serverRetryable: serverRetryable
        ) {
            return known
        }
        return mapAccountDeleteHTTPFallback(
            httpStatus: httpStatus,
            code: code,
            message: message,
            serverRetryable: serverRetryable,
            rawBody: rawBody
        )
    }
}

private extension ProfileAndAccountAPIClient {
    static func parseAccountDeleteSuccess(_ data: Data) -> Result<AccountDeletionResult, AppError> {
        guard let decoded = try? JSONDecoder().decode(AccountDeletionResponseDTO.self, from: data),
              decoded.deleted == true else {
            return .failure(
                AppError(
                    code: .unavailable,
                    message: "Account deletion response could not be verified. Please retry.",
                    retryable: true
                )
            )
        }
        return .success(
            AccountDeletionResult(
                deleted: true,
                idempotent: decoded.idempotent ?? false,
                storageRemoved: decoded.storageRemoved ?? StorageCleanupCounts()
            )
        )
    }

    static func mapKnownAccountDeleteCode(
        code: String,
        message: String?,
        serverRetryable: Bool?
    ) -> AppError? {
        switch code {
        case "SOLE_ADMIN_BLOCKED":
            return AppError(
                code: .conflict,
                message: message ?? "Assign another active admin before deleting this admin account.",
                retryable: serverRetryable ?? false
            )
        case "ACCOUNT_DELETION_IN_PROGRESS":
            return AppError(
                code: .conflict,
                message: message ?? "Account deletion is already in progress. Please wait and try again.",
                retryable: serverRetryable ?? true
            )
        case "ACCOUNT_DELETION_CONFLICT":
            return AppError(
                code: .conflict,
                message: message ?? "Account deletion could not be finalized. Please retry.",
                retryable: serverRetryable ?? true
            )
        case "STAGING_ACCOUNT_ACTION_BLOCKED":
            return AppError(
                code: .forbidden,
                message: message ?? "Account deletion is blocked on this staging environment.",
                retryable: serverRetryable ?? false
            )
        case "PARTIAL_STORAGE_CLEANUP":
            return AppError(
                code: .unavailable,
                message: message ?? "Uploaded media cleanup did not finish. Please retry deletion.",
                retryable: serverRetryable ?? true
            )
        case "UNCONFIGURED":
            return AppError(
                code: .unavailable,
                message: message ?? "Account deletion service is not configured on this server.",
                retryable: serverRetryable ?? false
            )
        case "INTERNAL_ERROR":
            return AppError(
                code: .unavailable,
                message: message ?? "Account deletion failed temporarily. Please retry.",
                retryable: serverRetryable ?? true
            )
        default:
            return nil
        }
    }

    static func mapAccountDeleteHTTPFallback(
        httpStatus: Int,
        code: String,
        message: String?,
        serverRetryable: Bool?,
        rawBody: String
    ) -> AppError {
        if httpStatus == 404 || code == "NOT_FOUND" {
            return AppError(
                code: .unavailable,
                message: "Account deletion service is not yet enabled on this server.",
                retryable: serverRetryable ?? true
            )
        }
        if httpStatus == 401 || code == "UNAUTHENTICATED" {
            return AppError(
                code: .unauthenticated,
                message: message ?? "Sign in again before deleting your account.",
                retryable: serverRetryable ?? false
            )
        }
        if httpStatus == 400 || code == "VALIDATION_ERROR" {
            return AppError(
                code: .validationError,
                message: message ?? "Explicit DELETE confirmation is required.",
                retryable: serverRetryable ?? false
            )
        }
        return SupabaseErrorMapper.mapError(
            httpStatus: httpStatus,
            data: Data(rawBody.utf8),
            fallbackLabel: "account deletion"
        )
    }

    func unconfiguredFailure<T>() -> Result<T, AppError> {
        .failure(AppError(code: .unavailable, message: "Supabase backend is not configured.", retryable: false))
    }

    func applyAuthHeaders(_ req: inout URLRequest, accessToken: String) {
        req.setValue(environment.supabaseAnonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("ios", forHTTPHeaderField: "X-Rhyvia-Platform")
        req.setValue(appVersion, forHTTPHeaderField: "X-Rhyvia-App-Version")
    }

    func execute<T>(
        _ req: URLRequest,
        fallback: String,
        parse: (Data) -> Result<T, AppError>
    ) async -> Result<T, AppError> {
        do {
            let (data, response) = try await loader.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                return .failure(AppError(code: .unavailable, message: "Network unavailable.", retryable: true))
            }
            if (200...299).contains(http.statusCode) { return parse(data) }
            let mapped = SupabaseErrorMapper.mapError(
                httpStatus: http.statusCode,
                data: data,
                fallbackLabel: fallback
            )
            return .failure(mapped)
        } catch {
            return .failure(AppError(code: .unavailable, message: "Could not reach RHYVIA servers.", retryable: true))
        }
    }
}

private struct ProfileUpdatePayload: Encodable {
    let username: String
    let displayName: String?
    let bio: String?
    let homeCountry: String?

    enum CodingKeys: String, CodingKey {
        case username, bio
        case displayName = "display_name"
        case homeCountry = "home_country"
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(username, forKey: .username)
        try container.encode(displayName, forKey: .displayName)
        try container.encode(bio, forKey: .bio)
        try container.encode(homeCountry, forKey: .homeCountry)
    }
}

private struct AccountDeleteRequestPayload: Encodable {
    let confirmation: String
}

private struct AccountDeletionResponseDTO: Decodable {
    let deleted: Bool?
    let idempotent: Bool?
    let storageRemoved: StorageCleanupCounts?
}

private struct EdgeFunctionErrorDTO: Decodable {
    let code: String?
    let error: String?
    let message: String?
    let retryable: Bool?
}
