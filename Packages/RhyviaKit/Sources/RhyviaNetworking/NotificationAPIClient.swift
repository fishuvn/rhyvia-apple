import Foundation
import RhyviaCore

public protocol NotificationRemoteDataSource: Sendable {
    func registerPushToken(
        accessToken: String,
        request: PushTokenRegistrationRequest
    ) async -> Result<String, AppError>

    func unregisterPushToken(
        accessToken: String,
        provider: PushProvider,
        token: String
    ) async -> Result<Void, AppError>

    func fetchNotifications(
        accessToken: String,
        limit: Int,
        offset: Int,
        unreadOnly: Bool
    ) async -> Result<[NotificationItem], AppError>

    func markNotificationRead(
        accessToken: String,
        notificationID: String,
        readAtISO: String
    ) async -> Result<Void, AppError>

    func markAllNotificationsRead(accessToken: String) async -> Result<Int, AppError>

    func fetchNotificationPreferences(
        accessToken: String,
        userID: String
    ) async -> Result<NotificationPreferences, AppError>

    func upsertNotificationPreferences(
        accessToken: String,
        preferences: NotificationPreferences
    ) async -> Result<NotificationPreferences, AppError>
}

private struct RegisterPushTokenRPCBody: Encodable {
    let platform: String
    let provider: String
    let environment: String
    let token: String
    let deviceIDHash: String
    let appVersion: String

    enum CodingKeys: String, CodingKey {
        case platform = "p_platform"
        case provider = "p_provider"
        case environment = "p_environment"
        case token = "p_token"
        case deviceIDHash = "p_device_id_hash"
        case appVersion = "p_app_version"
    }
}

private struct MarkReadPatchBody: Encodable {
    let readAt: String

    enum CodingKeys: String, CodingKey {
        case readAt = "read_at"
    }
}

private struct UpsertPreferencesBody: Encodable {
    let userID: String
    let pushEnabled: Bool
    let forumReplies: Bool
    let forumMentions: Bool
    let venueUpdates: Bool
    let reportUpdates: Bool

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case pushEnabled = "push_enabled"
        case forumReplies = "forum_replies"
        case forumMentions = "forum_mentions"
        case venueUpdates = "venue_updates"
        case reportUpdates = "report_updates"
    }
}

public struct NotificationAPIClient: NotificationRemoteDataSource {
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

    public func registerPushToken(
        accessToken: String,
        request: PushTokenRegistrationRequest
    ) async -> Result<String, AppError> {
        guard let url = environment.supabaseRPCURL("register_push_token") else {
            return .failure(unconfiguredError())
        }
        if let validationError = request.validate() {
            return .failure(AppError(code: .validationError, message: validationError))
        }
        let body = RegisterPushTokenRPCBody(
            platform: request.platform.rawValue,
            provider: request.provider.rawValue,
            environment: request.environment.rawValue,
            token: request.token.trimmingCharacters(in: .whitespacesAndNewlines),
            deviceIDHash: request.deviceIDHash.trimmingCharacters(in: .whitespacesAndNewlines),
            appVersion: request.appVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        guard let encoded = try? JSONEncoder().encode(body) else {
            return .failure(AppError(code: .internalError, message: "Failed to encode push token payload."))
        }
        let httpReq = makeRequest(url: url, method: "POST", accessToken: accessToken, body: encoded)
        return await execute(request: httpReq, label: "push token") { data in
            let text = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"")) ?? ""
            return .success(text)
        }
    }

    public func unregisterPushToken(
        accessToken: String,
        provider: PushProvider,
        token: String
    ) async -> Result<Void, AppError> {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .success(()) }
        guard let baseURL = environment.supabaseRestTableURL("device_push_tokens"),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return .failure(unconfiguredError())
        }
        components.queryItems = [
            URLQueryItem(name: "provider", value: "eq.\(provider.rawValue)"),
            URLQueryItem(name: "token", value: "eq.\(trimmed)"),
        ]
        guard let url = components.url else { return .failure(unconfiguredError()) }
        let httpReq = makeRequest(url: url, method: "DELETE", accessToken: accessToken, body: nil)
        return await execute(request: httpReq, label: "push token cleanup") { _ in .success(()) }
    }

    public func fetchNotifications(
        accessToken: String,
        limit: Int = 25,
        offset: Int = 0,
        unreadOnly: Bool = false
    ) async -> Result<[NotificationItem], AppError> {
        guard let baseURL = environment.supabaseRestTableURL("notifications"),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return .failure(unconfiguredError())
        }
        var items = [
            URLQueryItem(name: "order", value: "created_at.desc,id.desc"),
            URLQueryItem(name: "limit", value: String(min(max(limit, 1), 50))),
            URLQueryItem(name: "offset", value: String(max(offset, 0))),
        ]
        if unreadOnly {
            items.append(URLQueryItem(name: "read_at", value: "is.null"))
        }
        components.queryItems = items
        guard let url = components.url else { return .failure(unconfiguredError()) }
        let httpReq = makeRequest(url: url, method: "GET", accessToken: accessToken, body: nil)
        return await execute(request: httpReq, label: "notifications") { data in
            guard let decoded = try? JSONDecoder().decode([NotificationItem].self, from: data) else {
                return .failure(AppError(code: .unavailable, message: "Malformed notifications payload."))
            }
            return .success(decoded)
        }
    }

    public func markNotificationRead(
        accessToken: String,
        notificationID: String,
        readAtISO: String
    ) async -> Result<Void, AppError> {
        guard let baseURL = environment.supabaseRestTableURL("notifications"),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return .failure(unconfiguredError())
        }
        components.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(notificationID.trimmingCharacters(in: .whitespacesAndNewlines))"),
        ]
        guard let url = components.url,
              let encoded = try? JSONEncoder().encode(MarkReadPatchBody(readAt: readAtISO)) else {
            return .failure(unconfiguredError())
        }
        let httpReq = makeRequest(url: url, method: "PATCH", accessToken: accessToken, body: encoded)
        return await execute(request: httpReq, label: "notification") { _ in .success(()) }
    }

    public func markAllNotificationsRead(accessToken: String) async -> Result<Int, AppError> {
        guard let url = environment.supabaseRPCURL("mark_all_notifications_read") else {
            return .failure(unconfiguredError())
        }
        let httpReq = makeRequest(url: url, method: "POST", accessToken: accessToken, body: Data("{}".utf8))
        return await execute(request: httpReq, label: "notifications") { data in
            let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "0"
            return .success(Int(text) ?? 0)
        }
    }

    public func fetchNotificationPreferences(
        accessToken: String,
        userID: String
    ) async -> Result<NotificationPreferences, AppError> {
        guard let baseURL = environment.supabaseRestTableURL("notification_preferences"),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return .failure(unconfiguredError())
        }
        let cleanUID = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        components.queryItems = [
            URLQueryItem(name: "user_id", value: "eq.\(cleanUID)"),
            URLQueryItem(name: "limit", value: "1"),
        ]
        guard let url = components.url else { return .failure(unconfiguredError()) }
        let httpReq = makeRequest(url: url, method: "GET", accessToken: accessToken, body: nil)
        return await execute(request: httpReq, label: "notification preferences") { data in
            guard let decoded = try? JSONDecoder().decode([NotificationPreferences].self, from: data) else {
                return .failure(AppError(code: .unavailable, message: "Malformed preferences payload."))
            }
            return .success(decoded.first ?? NotificationPreferences(userID: cleanUID))
        }
    }

    public func upsertNotificationPreferences(
        accessToken: String,
        preferences: NotificationPreferences
    ) async -> Result<NotificationPreferences, AppError> {
        guard let baseURL = environment.supabaseRestTableURL("notification_preferences"),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return .failure(unconfiguredError())
        }
        components.queryItems = [URLQueryItem(name: "on_conflict", value: "user_id")]
        let body = UpsertPreferencesBody(
            userID: preferences.userID.trimmingCharacters(in: .whitespacesAndNewlines),
            pushEnabled: preferences.pushEnabled,
            forumReplies: preferences.forumReplies,
            forumMentions: preferences.forumMentions,
            venueUpdates: preferences.venueUpdates,
            reportUpdates: preferences.reportUpdates
        )
        guard let url = components.url,
              let encoded = try? JSONEncoder().encode(body) else {
            return .failure(unconfiguredError())
        }
        var httpReq = makeRequest(url: url, method: "POST", accessToken: accessToken, body: encoded)
        httpReq.setValue("resolution=merge-duplicates,return=representation", forHTTPHeaderField: "Prefer")
        return await execute(request: httpReq, label: "notification preferences") { data in
            let decoded = (try? JSONDecoder().decode([NotificationPreferences].self, from: data))?.first
            return .success(decoded ?? preferences)
        }
    }

    private func makeRequest(url: URL, method: String, accessToken: String, body: Data?) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 15
        request.setValue(environment.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ios", forHTTPHeaderField: "X-Rhyvia-Platform")
        request.setValue(appVersion, forHTTPHeaderField: "X-Rhyvia-App-Version")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        return request
    }

    private func execute<T>(
        request: URLRequest,
        label: String,
        decode: (Data) -> Result<T, AppError>
    ) async -> Result<T, AppError> {
        do {
            let (data, response) = try await loader.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failure(AppError(code: .unavailable, message: "Unexpected non-HTTP response.", retryable: true))
            }
            guard (200..<300).contains(http.statusCode) else {
                return .failure(
                    SupabaseErrorMapper.mapError(httpStatus: http.statusCode, data: data, fallbackLabel: label)
                )
            }
            return decode(data)
        } catch {
            return .failure(AppError(code: .unavailable, message: error.localizedDescription, retryable: true))
        }
    }

    private func unconfiguredError() -> AppError {
        AppError(code: .unavailable, message: "Supabase backend is not configured in this build.", retryable: false)
    }
}
