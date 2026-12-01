import Foundation
import RhyviaCore

public struct VenueHTTPResponse<Payload: Sendable>: Sendable {
    public let payload: Payload
    public let cacheMaxAgeSeconds: Int?

    public init(payload: Payload, cacheMaxAgeSeconds: Int? = nil) {
        self.payload = payload
        self.cacheMaxAgeSeconds = cacheMaxAgeSeconds
    }
}

public protocol VenueRemoteDataSource: Sendable {
    func fetchVenuesInBounds(
        _ query: VenueBoundsQuery
    ) async throws -> Result<VenueHTTPResponse<VenuesBoundsResponse>, AppError>

    func fetchNearbyVenues(
        _ query: VenueNearbyQuery
    ) async throws -> Result<VenueHTTPResponse<VenuesNearbyResponse>, AppError>

    func fetchVenueDetail(
        slug: String
    ) async throws -> Result<VenueHTTPResponse<PublicVenueDetailResponse>, AppError>

    func fetchMeta() async -> Result<MobileMetaResponse, AppError>
}

/// Public read-only Venue Discovery HTTP client for M3.5:
/// - `GET /api/venues/bounds`
/// - `GET /api/venues/nearby`
/// - `GET /api/venues/{slug}`
/// - `GET /api/v1/meta` (dynamic map style URLs)
///
/// Swift 6 strict concurrency & cancellation-safe. Never blindly retries 429 rate-limited responses.
public struct VenueAPIClient: VenueRemoteDataSource, Sendable {
    private let loader: any HTTPDataLoader
    private let environment: RhyviaEnvironment
    private let appVersion: String
    private let metaClient: MetaAPIClient

    public init(
        loader: any HTTPDataLoader = URLSession.shared,
        environment: RhyviaEnvironment,
        appVersion: String
    ) {
        self.loader = loader
        self.environment = environment
        self.appVersion = appVersion
        self.metaClient = MetaAPIClient(loader: loader, environment: environment, appVersion: appVersion)
    }

    public func fetchMeta() async -> Result<MobileMetaResponse, AppError> {
        await metaClient.fetchMeta()
    }

    public func fetchVenuesInBounds(
        _ query: VenueBoundsQuery
    ) async throws -> Result<VenueHTTPResponse<VenuesBoundsResponse>, AppError> {
        guard query.bounds.isValid else {
            return .failure(AppError(code: .validationError, message: "Invalid map viewport bounds."))
        }
        guard let baseURL = environment.venuesBoundsEndpointURL,
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return .failure(AppError(code: .validationError, message: "Invalid venues bounds endpoint URL."))
        }

        var items: [URLQueryItem] = [
            URLQueryItem(name: "minLat", value: String(query.bounds.minLat)),
            URLQueryItem(name: "maxLat", value: String(query.bounds.maxLat)),
            URLQueryItem(name: "minLng", value: String(query.bounds.minLng)),
            URLQueryItem(name: "maxLng", value: String(query.bounds.maxLng)),
            URLQueryItem(name: "limit", value: String(min(max(query.limit, 1), 500))),
        ]
        appendCommonFilterItems(
            to: &items,
            filters: CommonVenueFilters(
                gameSlugs: query.gameSlugs,
                verifiedOnly: query.verifiedOnly,
                workingOnly: query.workingOnly,
                minCabinets: query.minCabinets,
                statusFilter: query.statusFilter,
                keyword: query.keyword
            )
        )
        components.queryItems = items

        guard let url = components.url else {
            return .failure(AppError(code: .validationError, message: "Invalid venues bounds query URL."))
        }
        return try await performJSONRequest(
            makeRequest(url: url),
            as: VenuesBoundsResponse.self,
            resourceLabel: "viewport venues"
        )
    }

    public func fetchNearbyVenues(
        _ query: VenueNearbyQuery
    ) async throws -> Result<VenueHTTPResponse<VenuesNearbyResponse>, AppError> {
        guard query.lat.isFinite, query.lng.isFinite, (-90.0...90.0).contains(query.lat) else {
            return .failure(AppError(code: .validationError, message: "Invalid location coordinates."))
        }
        guard let baseURL = environment.venuesNearbyEndpointURL,
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return .failure(AppError(code: .validationError, message: "Invalid nearby venues endpoint URL."))
        }

        let safeRadius = min(max(query.radiusKm, 1.0), 250.0)
        var items: [URLQueryItem] = [
            URLQueryItem(name: "lat", value: String(query.lat)),
            URLQueryItem(name: "lng", value: String(CabinetClusterEngine.normalizeLongitude(query.lng))),
            URLQueryItem(name: "radiusKm", value: String(safeRadius)),
            URLQueryItem(name: "limit", value: String(min(max(query.limit, 1), 100))),
            URLQueryItem(name: "offset", value: String(max(0, query.offset))),
        ]
        appendCommonFilterItems(
            to: &items,
            filters: CommonVenueFilters(
                gameSlugs: query.gameSlugs,
                verifiedOnly: query.verifiedOnly,
                workingOnly: query.workingOnly,
                minCabinets: query.minCabinets,
                statusFilter: query.statusFilter,
                keyword: query.keyword
            )
        )
        components.queryItems = items

        guard let url = components.url else {
            return .failure(AppError(code: .validationError, message: "Invalid nearby venues query URL."))
        }
        return try await performJSONRequest(
            makeRequest(url: url),
            as: VenuesNearbyResponse.self,
            resourceLabel: "nearby venues"
        )
    }

    public func fetchVenueDetail(
        slug: String
    ) async throws -> Result<VenueHTTPResponse<PublicVenueDetailResponse>, AppError> {
        let cleanSlug = slug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard VenueSlugValidator.isValid(cleanSlug) else {
            return .failure(AppError(code: .validationError, message: "Invalid venue slug."))
        }
        guard let url = environment.venueDetailEndpointURL(slug: cleanSlug) else {
            return .failure(AppError(code: .validationError, message: "Invalid venue detail URL."))
        }
        return try await performJSONRequest(
            makeRequest(url: url),
            as: PublicVenueDetailResponse.self,
            resourceLabel: "venue detail"
        )
    }

    private func makeRequest(url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ios", forHTTPHeaderField: "X-Rhyvia-Platform")
        request.setValue(appVersion, forHTTPHeaderField: "X-Rhyvia-App-Version")
        return request
    }

    private struct CommonVenueFilters {
        let gameSlugs: [String]
        let verifiedOnly: Bool
        let workingOnly: Bool
        let minCabinets: Int
        let statusFilter: VenueStatusFilter
        let keyword: String
    }

    private func appendCommonFilterItems(
        to items: inout [URLQueryItem],
        filters: CommonVenueFilters
    ) {
        let normalizedGames = filters.gameSlugs
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        if !normalizedGames.isEmpty {
            items.append(URLQueryItem(name: "games", value: normalizedGames.joined(separator: ",")))
        }
        if filters.verifiedOnly {
            items.append(URLQueryItem(name: "verifiedOnly", value: "true"))
        }
        if filters.workingOnly {
            items.append(URLQueryItem(name: "workingOnly", value: "true"))
        }
        if filters.minCabinets > 0 {
            items.append(URLQueryItem(name: "minCabinets", value: String(min(filters.minCabinets, 10_000))))
        }
        if let wireStatus = filters.statusFilter.wireValue {
            items.append(URLQueryItem(name: "status", value: wireStatus))
        }
        let trimmedKeyword = filters.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKeyword.isEmpty {
            items.append(URLQueryItem(name: "q", value: String(trimmedKeyword.prefix(100))))
        }
    }

    private func performJSONRequest<T: Decodable & Sendable>(
        _ request: URLRequest,
        as type: T.Type,
        resourceLabel: String
    ) async throws -> Result<VenueHTTPResponse<T>, AppError> {
        try Task.checkCancellation()
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await loader.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CancellationError()
        } catch {
            return .failure(AppError(code: .unavailable, message: error.localizedDescription, retryable: true))
        }

        guard let http = response as? HTTPURLResponse else {
            return .failure(AppError(code: .unavailable, message: "Unexpected non-HTTP response.", retryable: true))
        }
        guard (200..<300).contains(http.statusCode) else {
            return .failure(mapHTTPError(http: http, data: data, resourceLabel: resourceLabel))
        }

        do {
            let decoded = try JSONDecoder().decode(T.self, from: data)
            let maxAge = parseCacheMaxAge(http.value(forHTTPHeaderField: "Cache-Control"))
            return .success(VenueHTTPResponse(payload: decoded, cacheMaxAgeSeconds: maxAge))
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

    private func mapHTTPError(http: HTTPURLResponse, data: Data, resourceLabel: String) -> AppError {
        let envelope = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data)
        let message = envelope?.message.flatMap { $0.isEmpty ? nil : $0 }
            ?? envelope?.error.flatMap { $0.isEmpty ? nil : $0 }
            ?? "Failed to load \(resourceLabel) (HTTP \(http.statusCode))."

        switch http.statusCode {
        case 400:
            return AppError(code: .validationError, message: message, retryable: false)
        case 404:
            return AppError(code: .notFound, message: message, retryable: false)
        case 429:
            let retryHeader = http.value(forHTTPHeaderField: "Retry-After")
            let retryAfter = retryHeader.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            return AppError(code: .rateLimited, message: message, retryable: true, retryAfterSeconds: retryAfter)
        case 503:
            return AppError(code: .unavailable, message: message, retryable: true)
        default:
            let retryable = [500, 502, 504].contains(http.statusCode)
            return AppError(code: .unavailable, message: message, retryable: retryable)
        }
    }

    private func parseCacheMaxAge(_ header: String?) -> Int? {
        guard let header else { return nil }
        for part in header.split(separator: ",") {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if trimmed.hasPrefix("s-maxage="), let value = Int(trimmed.dropFirst("s-maxage=".count)) {
                return value
            }
            if trimmed.hasPrefix("max-age="), let value = Int(trimmed.dropFirst("max-age=".count)) {
                return value
            }
        }
        return nil
    }
}
