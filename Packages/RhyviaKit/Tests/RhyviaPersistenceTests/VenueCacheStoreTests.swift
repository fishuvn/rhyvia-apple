import Foundation
import Testing
import RhyviaCore
@testable import RhyviaPersistence

@Suite("VenueCacheStore SwiftData")
struct VenueCacheStoreTests {
    private func makeStore() throws -> RhyviaCacheStore {
        let container = try RhyviaCacheStore.makeContainer(inMemory: true)
        return RhyviaCacheStore(modelContainer: container)
    }

    private func makeVenue(id: String, slug: String, lat: Double, lng: Double, cabs: Int) -> VenueSummary {
        VenueSummary(
            id: id,
            slug: slug,
            name: "Arcade \(slug)",
            address: "1-1 Main St",
            city: "Tokyo",
            countryCode: "JP",
            lat: lat,
            lng: lng,
            status: .active,
            isVerified: true,
            totalCabinetCount: cabs,
            inventoryStatus: .confirmed,
            distanceKm: 4.2
        )
    }

    private func makeDetail(id: String, slug: String, name: String) -> PublicVenueDetailResponse {
        PublicVenueDetailResponse(
            venue: PublicVenueDetail(
                id: id,
                slug: slug,
                name: name,
                address: "1-1 Main St",
                city: "Tokyo",
                countryCode: "JP",
                lat: 35.6619,
                lng: 139.6987,
                hoursText: "10:00-23:00",
                status: .active,
                isVerified: true,
                verifiedAt: "2026-10-15T09:30:00Z",
                lastInventoryConfirmedAt: "2026-11-28T14:20:00Z",
                totalCabinetCount: 12,
                workingCabinetCount: 11,
                inventoryStatus: .confirmed
            )
        )
    }

    @Test("Supports antimeridian viewport lookup, monotonic writes, TTL staleness, and strips distanceKm")
    func antimeridianLookupMonotonicAndTTL() async throws {
        let store = try makeStore()
        let olderTime = Date(timeIntervalSince1970: 1_700_000_000)
        let newerTime = olderTime.addingTimeInterval(60)
        let staleTime = olderTime.addingTimeInterval(RhyviaCacheBounds.viewportVenuesTTLSeconds + 120)

        let fijiWest = makeVenue(id: "v1", slug: "fiji-west", lat: -17.7, lng: 179.4, cabs: 6)
        let fijiEast = makeVenue(id: "v2", slug: "fiji-east", lat: -17.8, lng: -179.6, cabs: 4)
        try await store.upsertViewportVenues([fijiWest, fijiEast], fetchedAt: newerTime, accessedAt: newerTime)

        // Older write must NOT overwrite newer record
        let staleOlder = makeVenue(id: "v1", slug: "fiji-west", lat: -17.7, lng: 179.4, cabs: 99)
        try await store.upsertViewportVenues([staleOlder], fetchedAt: olderTime, accessedAt: olderTime)

        let bounds = ViewportBounds(minLat: -20.0, minLng: 178.0, maxLat: -15.0, maxLng: -178.0)
        let fresh = await store.readViewportVenues(bounds: bounds, now: newerTime.addingTimeInterval(30))
        #expect(!fresh.isStale)
        #expect(fresh.venues.count == 2)
        let westRead = try #require(fresh.venues.first(where: { $0.id == "v1" }))
        #expect(westRead.totalCabinetCount == 6)
        #expect(westRead.distanceKm == nil)

        let stale = await store.readViewportVenues(bounds: bounds, now: staleTime)
        #expect(stale.isStale)
        #expect(stale.venues.count == 2)
    }

    @Test("Enforces bounded LRU caps for recent details (50) and nearby lookup")
    func enforcesRecentVenueCapAndNearbyLookup() async throws {
        let store = try makeStore()
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

        for idx in 0..<55 {
            let detail = makeDetail(id: "v-\(idx)", slug: "venue-\(idx)", name: "Venue \(idx)")
            let timestamp = baseDate.addingTimeInterval(TimeInterval(idx))
            try await store.saveRecentVenueDetail(detail, fetchedAt: timestamp, viewedAt: timestamp)
        }
        #expect(await store.recentVenueCount() == RhyviaCacheBounds.maxCachedVenues)
        #expect(await store.readRecentVenueDetail(slug: "venue-0", now: baseDate.addingTimeInterval(60)) == nil)

        let recent = try #require(
            await store.readRecentVenueDetail(slug: "venue-54", now: baseDate.addingTimeInterval(100))
        )
        #expect(!recent.isStale)
        #expect(recent.detail.venue.name == "Venue 54")

        let shibuya = makeVenue(id: "shibuya", slug: "round1-shibuya", lat: 35.6619, lng: 139.6987, cabs: 12)
        try await store.upsertViewportVenues([shibuya], fetchedAt: baseDate, accessedAt: baseDate)
        let nearby = await store.readNearbyCachedVenues(
            lat: 35.6610,
            lng: 139.6990,
            radiusKm: 5.0,
            now: baseDate.addingTimeInterval(30)
        )
        #expect(nearby.venues.count == 1)
        #expect(nearby.venues[0].distanceKm != nil)
    }
}
