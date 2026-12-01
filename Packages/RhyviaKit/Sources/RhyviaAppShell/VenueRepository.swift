import Foundation
import RhyviaCore
import RhyviaNetworking
import RhyviaPersistence

public enum VenueListLoadResult: Equatable, Sendable {
    case live(
        venues: [VenueSummary],
        totalInBounds: Int?,
        truncated: Bool,
        fetchedAt: Date,
        cacheMaxAgeSeconds: Int?
    )
    case cached(
        venues: [VenueSummary],
        fetchedAt: Date,
        isStale: Bool,
        isOfflineFallback: Bool,
        notice: String
    )
    case unconfigured
    case failure(AppError)
}

public enum VenueDetailLoadResult: Equatable, Sendable {
    case live(detail: PublicVenueDetailResponse, fetchedAt: Date)
    case cached(detail: PublicVenueDetailResponse, fetchedAt: Date, isStale: Bool, notice: String?)
    case failure(AppError)
}

public protocol VenueRepositoryProtocol: Sendable {
    func loadMapStyles() async -> MobileMetaResponse.MapStylesConfig
    func loadVenuesInBounds(_ query: VenueBoundsQuery) async throws -> VenueListLoadResult
    func loadNearbyVenues(_ query: VenueNearbyQuery) async throws -> VenueListLoadResult
    func loadVenueDetail(slug: String, forceRefresh: Bool) async throws -> VenueDetailLoadResult
}

public struct DefaultVenueRepository: VenueRepositoryProtocol, Sendable {
    public static let defaultMapStyles = MobileMetaResponse.MapStylesConfig(
        light: "https://tiles.openfreemap.org/styles/liberty",
        dark: "https://tiles.openfreemap.org/styles/dark"
    )

    private let remote: any VenueRemoteDataSource
    private let cache: any VenueCacheProtocol
    private let nowProvider: @Sendable () -> Date

    public init(
        remote: any VenueRemoteDataSource,
        cache: any VenueCacheProtocol,
        nowProvider: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.remote = remote
        self.cache = cache
        self.nowProvider = nowProvider
    }

    public func loadMapStyles() async -> MobileMetaResponse.MapStylesConfig {
        switch await remote.fetchMeta() {
        case .success(let meta):
            return meta.mapStyles
        case .failure:
            return Self.defaultMapStyles
        }
    }

    public func loadVenuesInBounds(_ query: VenueBoundsQuery) async throws -> VenueListLoadResult {
        try Task.checkCancellation()
        let now = nowProvider()
        switch try await remote.fetchVenuesInBounds(query) {
        case .success(let httpResponse):
            let payload = httpResponse.payload
            if !payload.configured {
                return .unconfigured
            }
            if !payload.venues.isEmpty {
                try? await cache.upsertViewportVenues(payload.venues, fetchedAt: now, accessedAt: now)
            }
            return .live(
                venues: payload.venues,
                totalInBounds: payload.meta.totalInBounds,
                truncated: payload.meta.truncated,
                fetchedAt: now,
                cacheMaxAgeSeconds: httpResponse.cacheMaxAgeSeconds
            )
        case .failure(let error):
            if error.code == .rateLimited || error.code == .validationError {
                return .failure(error)
            }
            let cached = await cache.readViewportVenues(bounds: query.bounds, now: now)
            let matched = Self.filterCachedVenues(
                cached.venues,
                statusFilter: query.statusFilter,
                keyword: query.keyword,
                limit: query.limit
            )
            if !matched.isEmpty, let fetchedAt = cached.fetchedAt {
                return .cached(
                    venues: matched,
                    fetchedAt: fetchedAt,
                    isStale: true,
                    isOfflineFallback: true,
                    notice: "Offline fallback — showing cached venues in this area."
                )
            }
            return .failure(error)
        }
    }

    public func loadNearbyVenues(_ query: VenueNearbyQuery) async throws -> VenueListLoadResult {
        try Task.checkCancellation()
        let now = nowProvider()
        switch try await remote.fetchNearbyVenues(query) {
        case .success(let httpResponse):
            let payload = httpResponse.payload
            if !payload.configured {
                return .unconfigured
            }
            if !payload.venues.isEmpty {
                try? await cache.upsertViewportVenues(payload.venues, fetchedAt: now, accessedAt: now)
            }
            return .live(
                venues: payload.venues,
                totalInBounds: nil,
                truncated: false,
                fetchedAt: now,
                cacheMaxAgeSeconds: httpResponse.cacheMaxAgeSeconds
            )
        case .failure(let error):
            if error.code == .rateLimited || error.code == .validationError {
                return .failure(error)
            }
            let cached = await cache.readNearbyCachedVenues(
                lat: query.lat,
                lng: query.lng,
                radiusKm: query.radiusKm,
                now: now
            )
            let matched = Array(
                Self.filterCachedVenues(
                    cached.venues,
                    statusFilter: query.statusFilter,
                    keyword: query.keyword,
                    limit: query.offset + query.limit
                ).dropFirst(max(0, query.offset))
            )
            if !matched.isEmpty, let fetchedAt = cached.fetchedAt {
                return .cached(
                    venues: matched,
                    fetchedAt: fetchedAt,
                    isStale: true,
                    isOfflineFallback: true,
                    notice: "Offline fallback — showing cached nearby venues."
                )
            }
            return .failure(error)
        }
    }

    public func loadVenueDetail(slug: String, forceRefresh: Bool) async throws -> VenueDetailLoadResult {
        try Task.checkCancellation()
        let now = nowProvider()
        let cached = await cache.readRecentVenueDetail(slug: slug, now: now)
        if !forceRefresh, let cached, !cached.isStale {
            return .cached(detail: cached.detail, fetchedAt: cached.fetchedAt, isStale: false, notice: nil)
        }

        switch try await remote.fetchVenueDetail(slug: slug) {
        case .success(let httpResponse):
            try? await cache.saveRecentVenueDetail(httpResponse.payload, fetchedAt: now, viewedAt: now)
            return .live(detail: httpResponse.payload, fetchedAt: now)
        case .failure(let error):
            if let cached {
                let notice = error.code == .rateLimited
                    ? "Rate limited (429) — showing cached venue details."
                    : "Offline — showing cached venue details."
                return .cached(detail: cached.detail, fetchedAt: cached.fetchedAt, isStale: true, notice: notice)
            }
            return .failure(error)
        }
    }

    private static func filterCachedVenues(
        _ venues: [VenueSummary],
        statusFilter: VenueStatusFilter,
        keyword: String,
        limit: Int
    ) -> [VenueSummary] {
        let trimmedKeyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = venues.filter { venue in
            if statusFilter == .openAndTempClosed && venue.status == .permanentlyClosed {
                return false
            }
            if let wire = statusFilter.wireValue, wire != "all", venue.status.rawValue != wire {
                return false
            }
            if !trimmedKeyword.isEmpty {
                let haystack = "\(venue.name) \(venue.city) \(venue.address)".lowercased()
                if !haystack.contains(trimmedKeyword) {
                    return false
                }
            }
            return true
        }
        return Array(filtered.prefix(max(1, limit)))
    }
}
