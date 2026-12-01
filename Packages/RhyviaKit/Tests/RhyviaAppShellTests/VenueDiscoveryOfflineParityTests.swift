import Foundation
import Testing
import RhyviaCore
@testable import RhyviaAppShell

private actor OfflineStatusRepo: VenueRepositoryProtocol {
    let venues: [VenueSummary]

    init(venues: [VenueSummary]) {
        self.venues = venues
    }

    func loadMapStyles() async -> MobileMetaResponse.MapStylesConfig {
        DefaultVenueRepository.defaultMapStyles
    }

    func loadVenuesInBounds(_ query: VenueBoundsQuery) async throws -> VenueListLoadResult {
        .cached(
            venues: venues,
            fetchedAt: Date(),
            isStale: true,
            isOfflineFallback: true,
            notice: "Offline fallback"
        )
    }

    func loadNearbyVenues(_ query: VenueNearbyQuery) async throws -> VenueListLoadResult {
        .cached(
            venues: venues,
            fetchedAt: Date(),
            isStale: true,
            isOfflineFallback: true,
            notice: "Offline fallback"
        )
    }

    func loadVenueDetail(slug: String, forceRefresh: Bool) async throws -> VenueDetailLoadResult {
        .failure(AppError(code: .notFound, message: "Not found"))
    }
}

@MainActor
private final class NoopLocationProvider: OneShotLocationProviding {
    func requestCurrentLocation() async -> LocationFixResult { .permissionDenied }
}

@MainActor
@Suite("VenueDiscoveryOfflineParity")
struct VenueDiscoveryOfflineParityTests {
    @Test("Excludes permanently closed venues under default Open & temp closed filter")
    func excludesPermanentlyClosedByDefault() async {
        let activeVenue = VenueSummary(
            id: "00000000-0000-4000-8000-000000000001",
            slug: "round1-shibuya",
            name: "Round1 Shibuya",
            lat: 35.6619,
            lng: 139.6987,
            status: .active,
            isVerified: true,
            totalCabinetCount: 12,
            inventoryStatus: .confirmed
        )
        let closedVenue = VenueSummary(
            id: "00000000-0000-4000-8000-000000000999",
            slug: "closed-arcade",
            name: "Closed Arcade",
            lat: 35.662,
            lng: 139.699,
            status: .permanentlyClosed,
            isVerified: true,
            totalCabinetCount: 4,
            inventoryStatus: .confirmed
        )

        let store = VenueDiscoveryStore(
            repository: OfflineStatusRepo(venues: [activeVenue, closedVenue]),
            locationProvider: NoopLocationProvider(),
            viewportDebounceNanoseconds: 0
        )

        store.searchThisArea()
        await store.awaitActiveSearchForTesting()
        #expect(store.qualifyingVenues.map(\.slug) == ["round1-shibuya"])
        #expect(store.clusterOutput.totalVenues == 1)

        store.updateStatusFilter(.all)
        await store.awaitActiveSearchForTesting()
        #expect(store.qualifyingVenues.count == 2)
    }
}
