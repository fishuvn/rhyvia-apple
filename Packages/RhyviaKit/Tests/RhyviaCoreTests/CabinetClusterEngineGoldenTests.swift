import CryptoKit
import Foundation
import Testing
@testable import RhyviaCore

private struct GoldenFixtureFile: Decodable {
    let schemaVersion: Int
    let engineVersion: Int
    let constants: GoldenConstants
    let scenarios: [GoldenScenario]
}

private struct GoldenConstants: Decodable {
    let clusterPixelRadius: Double
    let individualMinZoom: Double
    let colocatedDistanceMeters: Double
}

private struct GoldenScenario: Decodable {
    let name: String
    let description: String
    let input: GoldenInput
    let expected: GoldenExpected
}

private struct GoldenInput: Decodable {
    let venues: [VenueSummary]
    let zoom: Double
    let filter: ClusterFilterOptions?
    let radiusPx: Double?
    let totalInBounds: Int?
    let truncated: Bool?
}

private struct GoldenExpected: Decodable {
    let engineVersion: Int
    let zoom: Double
    let effectiveZoom: Double
    let totalVenues: Int
    let totalCabinets: Int
    let unknownInventoryVenueCount: Int
    let totalInBounds: Int?
    let truncated: Bool
    let isExhaustive: Bool
    let filteredByGames: [String]
    let workingOnly: Bool
    let markers: [GoldenMarker]
}

private struct GoldenMarker: Decodable {
    let kind: String
    let id: String
    let venueId: String?
    let slug: String?
    let name: String?
    let lat: Double
    let lng: Double
    let cabinetCount: Int?
    let workingCount: Int?
    let inventoryStatus: InventoryStatus?
    let badgeLabel: String
    let isVerified: Bool?
    let openReportsCount: Int?
    let totalCabinets: Int?
    let venueCount: Int?
    let unknownInventoryVenueCount: Int?
    let summaryLabel: String?
    let isColocated: Bool?
    let bounds: ClusterBounds?
    let memberVenueIds: [String]?
}

@Suite("CabinetClusterEngine Golden Parity")
struct CabinetClusterEngineGoldenTests {
    private func loadGoldenFixture() throws -> GoldenFixtureFile {
        let url = try #require(
            Bundle.module.url(
                forResource: "venue-clustering-golden.v1",
                withExtension: "json",
                subdirectory: "Fixtures"
            )
        )
        let data = try Data(contentsOf: url)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        #expect(digest == "3c0651c9c58ad2e967b62590007ce80209e4b73bbef9981593c14b0c91d82c4c")
        return try JSONDecoder().decode(GoldenFixtureFile.self, from: data)
    }

    @Test("Matches all 14 shared M3.2 golden scenarios identically")
    func matchesAllGoldenScenarios() throws {
        let fixture = try loadGoldenFixture()
        #expect(fixture.engineVersion == CabinetClusterEngine.engineVersion)
        #expect(fixture.constants.clusterPixelRadius == CabinetClusterEngine.clusterPixelRadius)
        #expect(fixture.constants.individualMinZoom == CabinetClusterEngine.individualMinZoom)
        #expect(fixture.constants.colocatedDistanceMeters == CabinetClusterEngine.colocatedDistanceMeters)
        #expect(fixture.scenarios.count == 14)

        for scenario in fixture.scenarios {
            let input = ClusterInput(
                venues: scenario.input.venues,
                zoom: scenario.input.zoom,
                filter: scenario.input.filter,
                radiusPx: scenario.input.radiusPx,
                totalInBounds: scenario.input.totalInBounds,
                truncated: scenario.input.truncated ?? false
            )
            let actual = CabinetClusterEngine.clusterVenues(input)
            assertScenarioMatches(name: scenario.name, actual: actual, expected: scenario.expected)
        }
    }

    @Test("Preserves deterministic output under reversed and rotated venue ordering")
    func inputOrderInvarianceAcrossAllScenarios() throws {
        let fixture = try loadGoldenFixture()
        for scenario in fixture.scenarios where scenario.input.venues.count > 1 {
            let base = ClusterInput(
                venues: scenario.input.venues,
                zoom: scenario.input.zoom,
                filter: scenario.input.filter,
                radiusPx: scenario.input.radiusPx,
                totalInBounds: scenario.input.totalInBounds,
                truncated: scenario.input.truncated ?? false
            )
            let reversed = ClusterInput(
                venues: Array(scenario.input.venues.reversed()),
                zoom: scenario.input.zoom,
                filter: scenario.input.filter,
                radiusPx: scenario.input.radiusPx,
                totalInBounds: scenario.input.totalInBounds,
                truncated: scenario.input.truncated ?? false
            )
            let rotatedVenues = Array(scenario.input.venues.dropFirst() + scenario.input.venues.prefix(1))
            let rotated = ClusterInput(
                venues: rotatedVenues,
                zoom: scenario.input.zoom,
                filter: scenario.input.filter,
                radiusPx: scenario.input.radiusPx,
                totalInBounds: scenario.input.totalInBounds,
                truncated: scenario.input.truncated ?? false
            )
            let baseOutput = CabinetClusterEngine.clusterVenues(base)
            #expect(CabinetClusterEngine.clusterVenues(reversed) == baseOutput, "Reversed failed: \(scenario.name)")
            #expect(CabinetClusterEngine.clusterVenues(rotated) == baseOutput, "Rotated failed: \(scenario.name)")
        }
    }

    @Test("Validates slugs, JS rounding ties, FNV-1a UTF-8, and antimeridian geometry helpers")
    func validatesGeometryAndHelpers() {
        #expect(VenueSlugValidator.isValid("round1-shibuya"))
        #expect(!VenueSlugValidator.isValid("Round1_Shibuya"))
        #expect(!VenueSlugValidator.isValid("../etc/passwd"))
        #expect(CabinetClusterEngine.jsRound(-0.5) == 0.0)
        #expect(CabinetClusterEngine.jsRound(-1.5) == -1.0)
        #expect(CabinetClusterEngine.jsRound(0.5) == 1.0)
        #expect(CabinetClusterEngine.fnv1a32Hex("hello") == "4f9f2cab")

        let crossingBounds = ViewportBounds(minLat: -20.0, minLng: 170.0, maxLat: 20.0, maxLng: -170.0)
        #expect(VenueDiscoveryGeometry.containsPoint(bounds: crossingBounds, lat: 0.0, lng: 179.5))
        #expect(VenueDiscoveryGeometry.containsPoint(bounds: crossingBounds, lat: 0.0, lng: -179.5))
        #expect(!VenueDiscoveryGeometry.containsPoint(bounds: crossingBounds, lat: 0.0, lng: 150.0))

        let baseBounds = ViewportBounds(minLat: 35.6, minLng: 139.6, maxLat: 35.7, maxLng: 139.8)
        let minorShift = ViewportBounds(minLat: 35.602, minLng: 139.602, maxLat: 35.702, maxLng: 139.802)
        let majorShift = ViewportBounds(minLat: 35.65, minLng: 139.65, maxLat: 35.75, maxLng: 139.85)
        #expect(!VenueDiscoveryGeometry.hasMeaningfulBoundsShift(
            previous: baseBounds,
            next: minorShift,
            previousZoom: 12.0,
            nextZoom: 12.2
        ))
        #expect(VenueDiscoveryGeometry.hasMeaningfulBoundsShift(
            previous: baseBounds,
            next: majorShift,
            previousZoom: 12.0,
            nextZoom: 12.0
        ))
        #expect(VenueDiscoveryGeometry.formatFreshnessTimestamp("2026-10-15T09:30:00Z") == "2026-10-15")
        #expect(VenueDiscoveryGeometry.formatDistanceCompact(0.42) == "420 m")
        #expect(VenueDiscoveryGeometry.formatDistanceCompact(3.46) == "3.5 km")
    }

    private func assertScenarioMatches(name: String, actual: ClusterOutput, expected: GoldenExpected) {
        #expect(actual.engineVersion == expected.engineVersion, "engineVersion: \(name)")
        #expect(actual.zoom == expected.zoom, "zoom: \(name)")
        #expect(actual.effectiveZoom == expected.effectiveZoom, "effectiveZoom: \(name)")
        #expect(actual.totalVenues == expected.totalVenues, "totalVenues: \(name)")
        #expect(actual.totalCabinets == expected.totalCabinets, "totalCabinets: \(name)")
        #expect(actual.unknownInventoryVenueCount == expected.unknownInventoryVenueCount, "unknownCount: \(name)")
        #expect(actual.totalInBounds == expected.totalInBounds, "totalInBounds: \(name)")
        #expect(actual.truncated == expected.truncated, "truncated: \(name)")
        #expect(actual.isExhaustive == expected.isExhaustive, "isExhaustive: \(name)")
        #expect(actual.filteredByGames == expected.filteredByGames, "filteredByGames: \(name)")
        #expect(actual.workingOnly == expected.workingOnly, "workingOnly: \(name)")
        #expect(actual.markers.count == expected.markers.count, "markers.count: \(name)")

        for (actualMarker, expectedMarker) in zip(actual.markers, expected.markers) {
            assertMarkerMatches(scenario: name, actual: actualMarker, expected: expectedMarker)
        }
    }

    private func assertMarkerMatches(scenario: String, actual: ClusterMarker, expected: GoldenMarker) {
        switch (actual, expected.kind) {
        case (.venue(let venue), "venue"):
            #expect(venue.id == expected.id, "\(scenario) venue.id")
            #expect(venue.venueId == expected.venueId, "\(scenario) venueId")
            #expect(venue.slug == expected.slug, "\(scenario) slug")
            #expect(venue.lat == expected.lat, "\(scenario) lat")
            #expect(venue.lng == expected.lng, "\(scenario) lng")
            #expect(venue.cabinetCount == expected.cabinetCount, "\(scenario) cabinetCount")
            #expect(venue.workingCount == expected.workingCount, "\(scenario) workingCount")
            #expect(venue.inventoryStatus == expected.inventoryStatus, "\(scenario) inventoryStatus")
            #expect(venue.badgeLabel == expected.badgeLabel, "\(scenario) badgeLabel")
            #expect(venue.isVerified == expected.isVerified, "\(scenario) isVerified")
            #expect(venue.openReportsCount == expected.openReportsCount, "\(scenario) openReportsCount")
        case (.cluster(let cluster), "cluster"):
            #expect(cluster.id == expected.id, "\(scenario) cluster.id")
            #expect(cluster.lat == expected.lat, "\(scenario) lat")
            #expect(cluster.lng == expected.lng, "\(scenario) lng")
            #expect(cluster.totalCabinets == expected.totalCabinets, "\(scenario) totalCabinets")
            #expect(cluster.venueCount == expected.venueCount, "\(scenario) venueCount")
            #expect(cluster.unknownInventoryVenueCount == expected.unknownInventoryVenueCount, "\(scenario) unknown")
            #expect(cluster.badgeLabel == expected.badgeLabel, "\(scenario) badgeLabel")
            #expect(cluster.summaryLabel == expected.summaryLabel, "\(scenario) summaryLabel")
            #expect(cluster.isColocated == expected.isColocated, "\(scenario) isColocated")
            #expect(cluster.bounds == expected.bounds, "\(scenario) bounds")
            #expect(cluster.memberVenueIds == expected.memberVenueIds, "\(scenario) memberVenueIds")
        default:
            Issue.record("Marker kind mismatch in \(scenario): expected \(expected.kind), got \(actual)")
        }
    }
}
