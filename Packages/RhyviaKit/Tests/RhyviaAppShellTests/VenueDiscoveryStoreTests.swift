import Foundation
import Testing
import RhyviaCore
@testable import RhyviaAppShell

private actor FakeVenueRepository: VenueRepositoryProtocol {
    var boundsHandler: @Sendable (VenueBoundsQuery) async throws -> VenueListLoadResult = { _ in
        .live(venues: [], totalInBounds: 0, truncated: false, fetchedAt: Date(), cacheMaxAgeSeconds: 30)
    }
    var nearbyHandler: @Sendable (VenueNearbyQuery) async throws -> VenueListLoadResult = { _ in
        .live(venues: [], totalInBounds: nil, truncated: false, fetchedAt: Date(), cacheMaxAgeSeconds: 30)
    }
    var detailHandler: @Sendable (String, Bool) async throws -> VenueDetailLoadResult = { _, _ in
        .failure(AppError(code: .notFound, message: "Not found"))
    }
    private(set) var boundsQueries: [VenueBoundsQuery] = []
    private(set) var nearbyQueries: [VenueNearbyQuery] = []

    func setBoundsHandler(_ handler: @escaping @Sendable (VenueBoundsQuery) async throws -> VenueListLoadResult) {
        boundsHandler = handler
    }

    func setNearbyHandler(_ handler: @escaping @Sendable (VenueNearbyQuery) async throws -> VenueListLoadResult) {
        nearbyHandler = handler
    }

    func setDetailHandler(_ handler: @escaping @Sendable (String, Bool) async throws -> VenueDetailLoadResult) {
        detailHandler = handler
    }

    func loadMapStyles() async -> MobileMetaResponse.MapStylesConfig {
        DefaultVenueRepository.defaultMapStyles
    }

    func loadVenuesInBounds(_ query: VenueBoundsQuery) async throws -> VenueListLoadResult {
        boundsQueries.append(query)
        return try await boundsHandler(query)
    }

    func loadNearbyVenues(_ query: VenueNearbyQuery) async throws -> VenueListLoadResult {
        nearbyQueries.append(query)
        return try await nearbyHandler(query)
    }

    func loadVenueDetail(slug: String, forceRefresh: Bool) async throws -> VenueDetailLoadResult {
        try await detailHandler(slug, forceRefresh)
    }
}

@MainActor
private final class FakeLocationProvider: OneShotLocationProviding {
    var result: LocationFixResult = .success(UserLocationFix(lat: 35.661, lng: 139.699, accuracyMeters: 25))
    private(set) var requestCount = 0

    func requestCurrentLocation() async -> LocationFixResult {
        requestCount += 1
        return result
    }
}

private actor AsyncGate {
    private var continuation: CheckedContinuation<Void, Never>?
    private var isOpen = false

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { cont in
            continuation = cont
        }
    }

    func open() {
        isOpen = true
        continuation?.resume()
        continuation = nil
    }
}

private enum VenueTestFixtures {
    static let tokyoVenues: [VenueSummary] = [
        VenueSummary(
            id: "00000000-0000-4000-8000-000000000001",
            slug: "round1-shibuya",
            name: "Round1 Shibuya",
            address: "1-12-10 Udagawacho",
            city: "Tokyo",
            countryCode: "JP",
            lat: 35.6619,
            lng: 139.6987,
            status: .active,
            isVerified: true,
            verifiedAt: "2026-10-15T09:30:00Z",
            lastInventoryConfirmedAt: "2026-11-28T14:20:00Z",
            totalCabinetCount: 12,
            inventoryStatus: .confirmed,
            games: [
                VenueGameAggregate(
                    slug: "maimai-dx",
                    name: "maimai DX",
                    shortName: "maimai",
                    cabinetCount: 4,
                    workingCount: 4
                ),
                VenueGameAggregate(
                    slug: "chunithm",
                    name: "CHUNITHM",
                    shortName: "CHUNI",
                    cabinetCount: 8,
                    workingCount: 8
                ),
            ],
            openReportsCount: 0
        ),
        VenueSummary(
            id: "00000000-0000-4000-8000-000000000002",
            slug: "gigo-shibuya",
            name: "GiGO Shibuya",
            address: "2-24-12 Dogenzaka",
            city: "Tokyo",
            countryCode: "JP",
            lat: 35.6594,
            lng: 139.7016,
            status: .active,
            isVerified: true,
            totalCabinetCount: 8,
            inventoryStatus: .confirmed,
            games: [
                VenueGameAggregate(
                    slug: "maimai-dx",
                    name: "maimai DX",
                    shortName: "maimai",
                    cabinetCount: 3,
                    workingCount: 2
                ),
                VenueGameAggregate(
                    slug: "chunithm",
                    name: "CHUNITHM",
                    shortName: "CHUNI",
                    cabinetCount: 5,
                    workingCount: 5
                ),
            ],
            openReportsCount: 1
        ),
        VenueSummary(
            id: "00000000-0000-4000-8000-000000000103",
            slug: "unverified-shibuya",
            name: "Unverified Arcade",
            address: "2-4-1 Shibuya",
            city: "Tokyo",
            countryCode: "JP",
            lat: 35.6602,
            lng: 139.7011,
            status: .active,
            isVerified: false,
            totalCabinetCount: 0,
            inventoryStatus: .unknown
        ),
    ]

    static func detailResponse(slug: String) -> PublicVenueDetailResponse {
        PublicVenueDetailResponse(
            venue: PublicVenueDetail(
                id: tokyoVenues[0].id,
                slug: slug,
                name: "Round1 Shibuya",
                address: "1-12-10 Udagawacho",
                city: "Tokyo",
                countryCode: "JP",
                lat: 35.6619,
                lng: 139.6987,
                hoursText: "Daily 10:00-23:50",
                status: .active,
                isVerified: true,
                verifiedAt: "2026-10-15T09:30:00Z",
                lastInventoryConfirmedAt: "2026-11-28T14:20:00Z",
                totalCabinetCount: 12,
                workingCabinetCount: 12,
                inventoryStatus: .confirmed
            )
        )
    }
}

@MainActor
@Suite("VenueDiscoveryStore")
struct VenueDiscoveryStoreTests {
    @Test("Clusters zoomed-out venues, preserves unknown count, and recomputes on game & working filters")
    func clustersAndFiltersCorrectly() async {
        let venues = VenueTestFixtures.tokyoVenues
        let repo = FakeVenueRepository()
        await repo.setBoundsHandler { _ in
            .live(venues: venues, totalInBounds: 3, truncated: false, fetchedAt: Date(), cacheMaxAgeSeconds: 30)
        }
        let store = VenueDiscoveryStore(
            repository: repo,
            locationProvider: FakeLocationProvider(),
            viewportDebounceNanoseconds: 0
        )

        store.onViewportChanged(
            MapViewportSnapshot(
                bounds: ViewportBounds(minLat: 35.0, minLng: 139.0, maxLat: 36.0, maxLng: 140.0),
                zoom: 8.0,
                userInitiated: false
            )
        )
        await store.awaitActiveSearchForTesting()

        #expect(store.clusterOutput.totalCabinets == 20)
        #expect(store.clusterOutput.totalVenues == 3)
        #expect(store.clusterOutput.unknownInventoryVenueCount == 1)
        #expect(store.clusterOutput.markers.count == 1)

        store.toggleGameFilter("maimai-dx")
        await store.awaitActiveSearchForTesting()
        #expect(store.clusterOutput.totalCabinets == 7)
        #expect(store.clusterOutput.totalVenues == 2)
        #expect(store.clusterOutput.unknownInventoryVenueCount == 0)

        store.toggleWorkingOnly()
        await store.awaitActiveSearchForTesting()
        #expect(store.clusterOutput.totalCabinets == 6)
    }

    @Test("Triggers Search This Area only after meaningful viewport shift")
    func searchThisAreaShiftThreshold() async {
        let venues = VenueTestFixtures.tokyoVenues
        let repo = FakeVenueRepository()
        await repo.setBoundsHandler { _ in
            .live(venues: venues, totalInBounds: 3, truncated: false, fetchedAt: Date(), cacheMaxAgeSeconds: 30)
        }
        let store = VenueDiscoveryStore(
            repository: repo,
            locationProvider: FakeLocationProvider(),
            viewportDebounceNanoseconds: 0
        )

        let initialBounds = ViewportBounds(minLat: 35.60, minLng: 139.60, maxLat: 35.70, maxLng: 139.80)
        store.onViewportChanged(MapViewportSnapshot(bounds: initialBounds, zoom: 12.0, userInitiated: false))
        await store.awaitActiveSearchForTesting()
        let initialCount = await repo.boundsQueries.count

        let minorPan = ViewportBounds(minLat: 35.603, minLng: 139.603, maxLat: 35.703, maxLng: 139.803)
        store.onViewportChanged(MapViewportSnapshot(bounds: minorPan, zoom: 12.1, userInitiated: true))
        #expect(!store.areaDirty)

        let majorPan = ViewportBounds(minLat: 35.66, minLng: 139.66, maxLat: 35.76, maxLng: 139.86)
        store.onViewportChanged(MapViewportSnapshot(bounds: majorPan, zoom: 12.1, userInitiated: true))
        #expect(store.areaDirty)
        #expect(await repo.boundsQueries.count == initialCount)

        store.searchThisArea()
        await store.awaitActiveSearchForTesting()
        #expect(!store.areaDirty)
        #expect(await repo.boundsQueries.count == initialCount + 1)
    }

    @Test("Cancels obsolete viewport requests and guards against out-of-order stale overwrites")
    func cancelsObsoleteRequestsAndGuardsOrder() async {
        let venues = VenueTestFixtures.tokyoVenues
        let firstStarted = AsyncGate()
        let firstRelease = AsyncGate()
        let repo = FakeVenueRepository()
        await repo.setBoundsHandler { query in
            if !query.verifiedOnly {
                await firstStarted.open()
                await firstRelease.wait()
                return .live(
                    venues: venues,
                    totalInBounds: 3,
                    truncated: false,
                    fetchedAt: Date(),
                    cacheMaxAgeSeconds: 30
                )
            }
            return .live(
                venues: [venues[0]],
                totalInBounds: 1,
                truncated: false,
                fetchedAt: Date(),
                cacheMaxAgeSeconds: 30
            )
        }
        let store = VenueDiscoveryStore(
            repository: repo,
            locationProvider: FakeLocationProvider(),
            viewportDebounceNanoseconds: 0
        )

        store.onViewportChanged(
            MapViewportSnapshot(
                bounds: ViewportBounds(minLat: 35.0, minLng: 139.0, maxLat: 36.0, maxLng: 140.0),
                zoom: 14.0,
                userInitiated: false
            )
        )
        await firstStarted.wait()

        store.toggleVerifiedOnly()
        await store.awaitActiveSearchForTesting()
        #expect(store.rawVenues.map(\.slug) == ["round1-shibuya"])

        await firstRelease.open()
        await Task.yield()
        #expect(store.rawVenues.map(\.slug) == ["round1-shibuya"])
    }

    @Test("Handles Locate Me, permission denial, and venue detail loading")
    func handlesLocationDetailAndPermissionDenial() async {
        let firstVenue = VenueTestFixtures.tokyoVenues[0]
        let repo = FakeVenueRepository()
        await repo.setNearbyHandler { _ in
            .live(venues: [firstVenue], totalInBounds: nil, truncated: false, fetchedAt: Date(), cacheMaxAgeSeconds: 30)
        }
        await repo.setDetailHandler { slug, _ in
            .live(detail: VenueTestFixtures.detailResponse(slug: slug), fetchedAt: Date())
        }

        let location = FakeLocationProvider()
        let store = VenueDiscoveryStore(repository: repo, locationProvider: location, viewportDebounceNanoseconds: 0)

        store.locateMeOnce()
        await store.awaitActiveLocationForTesting()
        await store.awaitActiveSearchForTesting()
        #expect(location.requestCount == 1)
        #expect(store.searchMode == .nearby)
        #expect(store.qualifyingVenues.first?.distanceKm != nil)

        store.openVenueDetail(slug: "round1-shibuya")
        await store.awaitActiveDetailForTesting()
        if case .loaded(let detail, _, _) = store.detailPresentation?.phase {
            #expect(detail.venue.hoursText == "Daily 10:00-23:50")
        } else {
            Issue.record("Expected loaded venue detail")
        }

        location.result = .permissionDenied
        store.locateMeOnce()
        await store.awaitActiveLocationForTesting()
        #expect(store.locationNotice?.contains("Location permission denied") == true)
    }

    @Test("Handles 429 stale fallback, truncated bounds, unconfigured state, and view/list sync")
    func handlesRateLimitTruncationUnconfiguredAndViewSync() async {
        let firstVenue = VenueTestFixtures.tokyoVenues[0]
        let allVenues = VenueTestFixtures.tokyoVenues
        let repo = FakeVenueRepository()
        await repo.setNearbyHandler { _ in
            .live(venues: [firstVenue], totalInBounds: nil, truncated: false, fetchedAt: Date(), cacheMaxAgeSeconds: 30)
        }
        let store = VenueDiscoveryStore(
            repository: repo,
            locationProvider: FakeLocationProvider(),
            viewportDebounceNanoseconds: 0
        )

        store.locateMeOnce()
        await store.awaitActiveLocationForTesting()
        await store.awaitActiveSearchForTesting()

        let rateLimitError = AppError(
            code: .rateLimited,
            message: "Rate limit exceeded",
            retryable: true,
            retryAfterSeconds: 18
        )
        await repo.setNearbyHandler { _ in .failure(rateLimitError) }
        store.refresh()
        await store.awaitActiveSearchForTesting()
        #expect(store.error?.code == .rateLimited)
        #expect(store.error?.retryAfterSeconds == 18)
        #expect(store.isStaleData)
        #expect(store.rawVenues.count == 1)

        await repo.setBoundsHandler { _ in
            .live(venues: allVenues, totalInBounds: 620, truncated: true, fetchedAt: Date(), cacheMaxAgeSeconds: 30)
        }
        store.searchThisArea()
        await store.awaitActiveSearchForTesting()
        #expect(store.truncated)
        #expect(!store.clusterOutput.isExhaustive)

        store.selectVenue(firstVenue, focusCamera: true)
        #expect(store.selectedVenue?.slug == "round1-shibuya")
        #expect(store.cameraCommand != nil)
        store.viewMode = .list
        #expect(store.viewMode == .list)

        await repo.setBoundsHandler { _ in .unconfigured }
        store.updateStatusFilter(.all)
        await store.awaitActiveSearchForTesting()
        #expect(store.isUnconfigured)
    }
}
