import Foundation
import SwiftData
import RhyviaCore

private struct NearbyCacheMatch {
    let venue: VenueSummary
    let fetchedAt: Date
    let distKm: Double
}

extension RhyviaCacheStore: VenueCacheProtocol {
    public func upsertViewportVenues(
        _ venues: [VenueSummary],
        fetchedAt: Date,
        accessedAt: Date
    ) throws {
        guard !venues.isEmpty else { return }
        let encoder = JSONEncoder()
        do {
            let existing = try modelContext.fetch(FetchDescriptor<CachedViewportVenue>())
            var byID = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })

            for venue in venues {
                // Never persist caller-relative distance_km in shared viewport cache.
                let sanitized = venue.withDistanceKm(nil)
                guard let encoded = try? encoder.encode(sanitized),
                      let payloadJSON = String(data: encoded, encoding: .utf8) else {
                    continue
                }
                if let current = byID[sanitized.id] {
                    if fetchedAt < current.fetchedAt {
                        continue
                    }
                    current.slug = sanitized.slug
                    current.lat = sanitized.lat
                    current.lng = sanitized.lng
                    current.payloadJSON = payloadJSON
                    current.fetchedAt = fetchedAt
                    current.lastAccessedAt = accessedAt
                } else {
                    let inserted = CachedViewportVenue(
                        id: sanitized.id,
                        slug: sanitized.slug,
                        lat: sanitized.lat,
                        lng: sanitized.lng,
                        payloadJSON: payloadJSON,
                        fetchedAt: fetchedAt,
                        lastAccessedAt: accessedAt
                    )
                    modelContext.insert(inserted)
                    byID[sanitized.id] = inserted
                }
            }

            try pruneViewportVenuesToCap(RhyviaCacheBounds.maxCachedViewportVenues)
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    public func readViewportVenues(bounds: ViewportBounds, now: Date) -> CachedVenueListSnapshot {
        let rows = (try? modelContext.fetch(FetchDescriptor<CachedViewportVenue>())) ?? []
        let decoder = JSONDecoder()
        let matches = rows.compactMap { row -> (venue: VenueSummary, fetchedAt: Date)? in
            guard VenueDiscoveryGeometry.containsPoint(bounds: bounds, lat: row.lat, lng: row.lng),
                  let data = row.payloadJSON.data(using: .utf8),
                  let venue = try? decoder.decode(VenueSummary.self, from: data) else {
                return nil
            }
            return (venue, row.fetchedAt)
        }
        guard let oldestFetched = matches.map(\.fetchedAt).min() else {
            return CachedVenueListSnapshot(venues: [], fetchedAt: nil, isStale: true)
        }
        let stale = RhyviaCacheBounds.isStale(
            cachedAt: oldestFetched,
            now: now,
            ttlSeconds: RhyviaCacheBounds.viewportVenuesTTLSeconds
        )
        return CachedVenueListSnapshot(
            venues: matches.map(\.venue),
            fetchedAt: oldestFetched,
            isStale: stale
        )
    }

    public func readNearbyCachedVenues(
        lat: Double,
        lng: Double,
        radiusKm: Double,
        now: Date
    ) -> CachedVenueListSnapshot {
        let rows = (try? modelContext.fetch(FetchDescriptor<CachedViewportVenue>())) ?? []
        let decoder = JSONDecoder()
        let matches = rows.compactMap { row -> NearbyCacheMatch? in
            let distKm = VenueDiscoveryGeometry.haversineDistanceKm(
                lat1: lat,
                lng1: lng,
                lat2: row.lat,
                lng2: row.lng
            )
            guard distKm <= radiusKm,
                  let data = row.payloadJSON.data(using: .utf8),
                  let venue = try? decoder.decode(VenueSummary.self, from: data) else {
                return nil
            }
            return NearbyCacheMatch(venue: venue.withDistanceKm(distKm), fetchedAt: row.fetchedAt, distKm: distKm)
        }
        .sorted { lhs, rhs in
            if lhs.distKm != rhs.distKm { return lhs.distKm < rhs.distKm }
            return lhs.venue.name < rhs.venue.name
        }

        guard let oldestFetched = matches.map(\.fetchedAt).min() else {
            return CachedVenueListSnapshot(venues: [], fetchedAt: nil, isStale: true)
        }
        let stale = RhyviaCacheBounds.isStale(
            cachedAt: oldestFetched,
            now: now,
            ttlSeconds: RhyviaCacheBounds.viewportVenuesTTLSeconds
        )
        return CachedVenueListSnapshot(
            venues: matches.map(\.venue),
            fetchedAt: oldestFetched,
            isStale: stale
        )
    }

    public func saveRecentVenueDetail(
        _ detail: PublicVenueDetailResponse,
        fetchedAt: Date,
        viewedAt: Date
    ) throws {
        let encoder = JSONEncoder()
        let encoded = try encoder.encode(detail)
        guard let payloadJSON = String(data: encoded, encoding: .utf8) else { return }

        let cleanSlug = detail.venue.slug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        do {
            let venueID = detail.venue.id
            let predicate = #Predicate<CachedRecentVenue> { $0.id == venueID }
            if let existing = try modelContext.fetch(FetchDescriptor<CachedRecentVenue>(predicate: predicate)).first {
                if fetchedAt < existing.fetchedAt {
                    return
                }
                existing.slug = cleanSlug
                existing.name = detail.venue.name
                existing.city = detail.venue.city
                existing.countryCode = detail.venue.countryCode
                existing.payloadJSON = payloadJSON
                existing.lastViewedAt = viewedAt
                existing.fetchedAt = fetchedAt
            } else {
                modelContext.insert(
                    CachedRecentVenue(
                        id: detail.venue.id,
                        slug: cleanSlug,
                        name: detail.venue.name,
                        city: detail.venue.city,
                        countryCode: detail.venue.countryCode,
                        payloadJSON: payloadJSON,
                        lastViewedAt: viewedAt,
                        fetchedAt: fetchedAt
                    )
                )
            }
            try pruneRecentVenuesToCap(RhyviaCacheBounds.maxCachedVenues)
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    public func readRecentVenueDetail(slug: String, now: Date) -> CachedVenueDetailSnapshot? {
        let normalizedSlug = slug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let predicate = #Predicate<CachedRecentVenue> { $0.slug == normalizedSlug }
        guard let row = (try? modelContext.fetch(FetchDescriptor<CachedRecentVenue>(predicate: predicate)))?.first,
              let data = row.payloadJSON.data(using: .utf8),
              let detail = try? JSONDecoder().decode(PublicVenueDetailResponse.self, from: data) else {
            return nil
        }
        let stale = RhyviaCacheBounds.isStale(
            cachedAt: row.fetchedAt,
            now: now,
            ttlSeconds: RhyviaCacheBounds.venueDetailTTLSeconds
        )
        return CachedVenueDetailSnapshot(detail: detail, fetchedAt: row.fetchedAt, isStale: stale)
    }

    public func viewportVenueCount() -> Int {
        (try? modelContext.fetchCount(FetchDescriptor<CachedViewportVenue>())) ?? 0
    }

    public func recentVenueCount() -> Int {
        (try? modelContext.fetchCount(FetchDescriptor<CachedRecentVenue>())) ?? 0
    }

    private func pruneViewportVenuesToCap(_ maxEntries: Int) throws {
        let allRows = try modelContext.fetch(FetchDescriptor<CachedViewportVenue>())
        guard allRows.count > maxEntries else { return }
        let ordered = allRows.sorted { lhs, rhs in
            if lhs.lastAccessedAt != rhs.lastAccessedAt {
                return lhs.lastAccessedAt > rhs.lastAccessedAt
            }
            return lhs.id < rhs.id
        }
        for victim in ordered.dropFirst(maxEntries) {
            modelContext.delete(victim)
        }
    }

    private func pruneRecentVenuesToCap(_ maxEntries: Int) throws {
        let allRows = try modelContext.fetch(FetchDescriptor<CachedRecentVenue>())
        guard allRows.count > maxEntries else { return }
        let ordered = allRows.sorted { lhs, rhs in
            if lhs.lastViewedAt != rhs.lastViewedAt {
                return lhs.lastViewedAt > rhs.lastViewedAt
            }
            return lhs.id < rhs.id
        }
        for victim in ordered.dropFirst(maxEntries) {
            modelContext.delete(victim)
        }
    }
}
