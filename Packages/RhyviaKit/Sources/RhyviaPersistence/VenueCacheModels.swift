import Foundation
import SwiftData
import RhyviaCore

/// Bounded spatial cache of public `VenueSummary` payloads for offline/stale viewport fallback.
/// Never stores user GPS coordinates, account tokens, or private moderation information.
@Model
public final class CachedViewportVenue {
    @Attribute(.unique) public var id: String
    public var slug: String
    public var lat: Double
    public var lng: Double
    public var payloadJSON: String
    public var fetchedAt: Date
    public var lastAccessedAt: Date

    public init(
        id: String,
        slug: String,
        lat: Double,
        lng: Double,
        payloadJSON: String,
        fetchedAt: Date = Date(),
        lastAccessedAt: Date = Date()
    ) {
        self.id = id
        self.slug = slug
        self.lat = lat
        self.lng = lng
        self.payloadJSON = payloadJSON
        self.fetchedAt = fetchedAt
        self.lastAccessedAt = lastAccessedAt
    }
}

public struct CachedVenueListSnapshot: Equatable, Sendable {
    public let venues: [VenueSummary]
    public let fetchedAt: Date?
    public let isStale: Bool

    public init(venues: [VenueSummary], fetchedAt: Date?, isStale: Bool) {
        self.venues = venues
        self.fetchedAt = fetchedAt
        self.isStale = isStale
    }
}

public struct CachedVenueDetailSnapshot: Equatable, Sendable {
    public let detail: PublicVenueDetailResponse
    public let fetchedAt: Date
    public let isStale: Bool

    public init(detail: PublicVenueDetailResponse, fetchedAt: Date, isStale: Bool) {
        self.detail = detail
        self.fetchedAt = fetchedAt
        self.isStale = isStale
    }
}

public protocol VenueCacheProtocol: Sendable {
    func upsertViewportVenues(_ venues: [VenueSummary], fetchedAt: Date, accessedAt: Date) async throws
    func readViewportVenues(bounds: ViewportBounds, now: Date) async -> CachedVenueListSnapshot
    func readNearbyCachedVenues(lat: Double, lng: Double, radiusKm: Double, now: Date) async -> CachedVenueListSnapshot
    func saveRecentVenueDetail(_ detail: PublicVenueDetailResponse, fetchedAt: Date, viewedAt: Date) async throws
    func readRecentVenueDetail(slug: String, now: Date) async -> CachedVenueDetailSnapshot?
    func viewportVenueCount() async -> Int
    func recentVenueCount() async -> Int
}
