import Foundation
import RhyviaCore

public protocol CatalogRemoteDataSource: Sendable {
    func fetchGames() async throws -> Result<[Game], AppError>
    func searchSongs(_ query: SongSearchQuery) async throws -> Result<SongSearchResponse, AppError>
}

/// Typed read-only catalog API client for M2:
/// - Games Directory via public Supabase PostgREST `public.games` (anon key, RLS-enforced)
/// - Song & Chart DB via `GET /api/songs` (pagination, facets, sorting, filtering)
///
/// Swift 6 strict concurrency & cancellation-safe: rethrows `CancellationError` without swallowing.
/// Retries safe read-only GET requests at most once on transient network or 429/502/503/504 errors.
public struct CatalogAPIClient: CatalogRemoteDataSource, Sendable {
    private let loader: any HTTPDataLoader
    private let environment: RhyviaEnvironment
    private let appVersion: String
    private let maxReadRetries: Int
    private let retryDelayNanoseconds: UInt64

    public init(
        loader: any HTTPDataLoader = URLSession.shared,
        environment: RhyviaEnvironment,
        appVersion: String,
        maxReadRetries: Int = 1,
        retryDelayNanoseconds: UInt64 = 250_000_000
    ) {
        self.loader = loader
        self.environment = environment
        self.appVersion = appVersion
        self.maxReadRetries = max(0, maxReadRetries)
        self.retryDelayNanoseconds = retryDelayNanoseconds
    }

    public func fetchGames() async throws -> Result<[Game], AppError> {
        guard let baseURL = environment.supabaseRestGamesURL,
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return .failure(
                AppError(
                    code: .unavailable,
                    message: "Supabase catalog endpoint is not configured for this environment.",
                    retryable: false
                )
            )
        }

        components.queryItems = [
            URLQueryItem(
                name: "select",
                value: "id,slug,name,short_name,publisher,accent_color,is_active,sort_order,created_at"
            ),
            URLQueryItem(name: "is_active", value: "eq.true"),
            URLQueryItem(name: "order", value: "sort_order.asc,name.asc"),
        ]

        guard let url = components.url else {
            return .failure(AppError(code: .validationError, message: "Invalid games catalog URL."))
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue(environment.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(environment.supabaseAnonKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ios", forHTTPHeaderField: "X-Rhyvia-Platform")
        request.setValue(appVersion, forHTTPHeaderField: "X-Rhyvia-App-Version")

        return try await executeReadWithRetry {
            try await self.performJSONRequest(request, as: [Game].self, resourceLabel: "games catalog")
        }
    }

    public func searchSongs(_ query: SongSearchQuery) async throws -> Result<SongSearchResponse, AppError> {
        guard let baseURL = environment.songsEndpointURL,
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return .failure(AppError(code: .validationError, message: "Invalid songs endpoint URL."))
        }

        let normalized = query.normalized()
        var items: [URLQueryItem] = []
        if let gameSlug = normalized.gameSlug { items.append(URLQueryItem(name: "game", value: gameSlug)) }
        if let searchText = normalized.query { items.append(URLQueryItem(name: "q", value: searchText)) }
        if let genre = normalized.genre { items.append(URLQueryItem(name: "genre", value: genre)) }
        if let difficulty = normalized.difficulty { items.append(URLQueryItem(name: "difficulty", value: difficulty)) }
        if let minLevel = normalized.minLevel { items.append(URLQueryItem(name: "minLevel", value: String(minLevel))) }
        if let maxLevel = normalized.maxLevel { items.append(URLQueryItem(name: "maxLevel", value: String(maxLevel))) }
        if let version = normalized.version { items.append(URLQueryItem(name: "version", value: version)) }
        items.append(URLQueryItem(name: "sort", value: normalized.sort.rawValue))
        items.append(URLQueryItem(name: "page", value: String(normalized.page)))
        items.append(URLQueryItem(name: "limit", value: String(normalized.limit)))
        if normalized.includeFacets {
            items.append(URLQueryItem(name: "includeFacets", value: "1"))
        }
        components.queryItems = items

        guard let url = components.url else {
            return .failure(AppError(code: .validationError, message: "Invalid songs query URL."))
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ios", forHTTPHeaderField: "X-Rhyvia-Platform")
        request.setValue(appVersion, forHTTPHeaderField: "X-Rhyvia-App-Version")

        return try await executeReadWithRetry {
            try await self.performJSONRequest(request, as: SongSearchResponse.self, resourceLabel: "song catalog")
        }
    }

    private func performJSONRequest<T: Decodable>(
        _ request: URLRequest,
        as type: T.Type,
        resourceLabel: String
    ) async throws -> Result<T, AppError> {
        try Task.checkCancellation()
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await loader.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CancellationError()
        } catch {
            return .failure(
                AppError(
                    code: .unavailable,
                    message: error.localizedDescription,
                    retryable: true
                )
            )
        }

        guard let http = response as? HTTPURLResponse else {
            return .failure(AppError(code: .unavailable, message: "Unexpected non-HTTP response.", retryable: true))
        }

        guard (200..<300).contains(http.statusCode) else {
            return .failure(mapHTTPError(statusCode: http.statusCode, data: data, resourceLabel: resourceLabel))
        }

        do {
            let decoded = try JSONDecoder().decode(T.self, from: data)
            return .success(decoded)
        } catch {
            return .failure(
                AppError(
                    code: .unavailable,
                    message: "Received malformed \(resourceLabel) response.",
                    retryable: false
                )
            )
        }
    }

    private func executeReadWithRetry<T>(
        _ operation: () async throws -> Result<T, AppError>
    ) async throws -> Result<T, AppError> {
        var attempt = 0
        while true {
            try Task.checkCancellation()
            let result = try await operation()
            switch result {
            case .success:
                return result
            case .failure(let error):
                guard error.retryable, attempt < maxReadRetries else {
                    return result
                }
                attempt += 1
                if retryDelayNanoseconds > 0 {
                    try await Task.sleep(nanoseconds: retryDelayNanoseconds * UInt64(attempt))
                }
            }
        }
    }

    private func mapHTTPError(statusCode: Int, data: Data, resourceLabel: String) -> AppError {
        let envelope = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data)
        let message = envelope?.message.flatMap { $0.isEmpty ? nil : $0 }
            ?? envelope?.error.flatMap { $0.isEmpty ? nil : $0 }
            ?? "Failed to load \(resourceLabel) (HTTP \(statusCode))."

        switch statusCode {
        case 400:
            return AppError(code: .validationError, message: message, retryable: false)
        case 401:
            return AppError(code: .unauthenticated, message: message, retryable: false)
        case 403:
            return AppError(code: .forbidden, message: message, retryable: false)
        case 404:
            return AppError(code: .notFound, message: message, retryable: false)
        case 429:
            return AppError(code: .rateLimited, message: message, retryable: true)
        default:
            let retryable = [502, 503, 504].contains(statusCode)
            return AppError(code: .unavailable, message: message, retryable: retryable)
        }
    }
}
