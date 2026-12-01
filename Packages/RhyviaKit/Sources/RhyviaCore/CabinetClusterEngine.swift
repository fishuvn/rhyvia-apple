import Foundation

/// Deterministic, cross-platform reference engine for cabinet-aware venue clustering (v1).
/// Matches `maimap/lib/venues/cluster-engine.ts` and `venue-clustering-golden.v1.json` identically.
public enum CabinetClusterEngine {
    public static let engineVersion = 1
    public static let clusterPixelRadius = 52.0
    public static let individualMinZoom = 14.0
    public static let colocatedDistanceMeters = 15.0
    public static let maxMercatorLat = 85.05112878
    public static let mercatorTileSize = 512.0
    public static let earthRadiusMeters = 6_371_008.8

    public static func jsRound(_ value: Double) -> Double {
        floor(value + 0.5)
    }

    public static func roundCoord(_ value: Double) -> Double {
        let rounded = jsRound(value * 1_000_000.0) / 1_000_000.0
        return rounded == 0.0 ? 0.0 : rounded
    }

    public static func normalizeLongitude(_ lng: Double) -> Double {
        let modFirst = (lng + 180.0).truncatingRemainder(dividingBy: 360.0)
        let modSecond = (modFirst + 360.0).truncatingRemainder(dividingBy: 360.0)
        let wrapped = modSecond - 180.0
        return wrapped == 0.0 ? 0.0 : wrapped
    }

    public static func quantizeZoom(_ zoom: Double) -> Double {
        guard zoom.isFinite else { return 0.0 }
        let clamped = min(max(zoom, 0.0), 22.0)
        let quantized = jsRound(clamped * 2.0) / 2.0
        return quantized == 0.0 ? 0.0 : quantized
    }

    public static func projectWebMercator(lat: Double, lng: Double, zoom: Double) -> MercatorPoint {
        let clampedLat = min(max(lat, -maxMercatorLat), maxMercatorLat)
        let normLng = normalizeLongitude(lng)
        let worldSize = mercatorTileSize * pow(2.0, zoom)
        let mercX = ((normLng + 180.0) / 360.0) * worldSize
        let sinLat = sin((clampedLat * .pi) / 180.0)
        let mercY = (0.5 - log((1.0 + sinLat) / (1.0 - sinLat)) / (4.0 * .pi)) * worldSize
        return MercatorPoint(pixelX: mercX, pixelY: mercY, worldSize: worldSize)
    }

    public static func haversineDistanceMeters(
        lat1: Double,
        lng1: Double,
        lat2: Double,
        lng2: Double
    ) -> Double {
        let toRad = Double.pi / 180.0
        let deltaLat = (lat2 - lat1) * toRad
        let deltaLng = (normalizeLongitude(lng2) - normalizeLongitude(lng1)) * toRad
        let radLat1 = lat1 * toRad
        let radLat2 = lat2 * toRad
        let sinHalfLat = sin(deltaLat / 2.0)
        let sinHalfLng = sin(deltaLng / 2.0)
        let hav = sinHalfLat * sinHalfLat + cos(radLat1) * cos(radLat2) * sinHalfLng * sinHalfLng
        let central = 2.0 * atan2(sqrt(hav), sqrt(max(0.0, 1.0 - hav)))
        return earthRadiusMeters * central
    }

    public static func fnv1a32Hex(_ input: String) -> String {
        var hash: UInt32 = 0x811c_9dc5
        for byte in input.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 0x0100_0193
        }
        let hexDigits: [Character] = Array("0123456789abcdef")
        var chars: [Character] = []
        chars.reserveCapacity(8)
        for shift in stride(from: 28, through: 0, by: -4) {
            let nibble = Int((hash >> UInt32(shift)) & 0x0f)
            chars.append(hexDigits[nibble])
        }
        return String(chars)
    }

    public static func deriveInventoryStatus(totalCabinetCount: Int, isVerified: Bool) -> InventoryStatus {
        if totalCabinetCount > 0 { return .confirmed }
        if isVerified { return .zeroConfirmed }
        return .unknown
    }

    public static func formatCabinetBadge(count: Int?, inventoryStatus: InventoryStatus) -> String {
        guard inventoryStatus != .unknown, let count else { return "?" }
        let safeCount = max(0, count)
        return safeCount >= 1000 ? "999+" : String(safeCount)
    }

    public static func formatClusterBadge(
        totalCabinets: Int,
        unknownInventoryVenueCount: Int,
        venueCount: Int
    ) -> String {
        if totalCabinets == 0 && unknownInventoryVenueCount == venueCount {
            return "?"
        }
        let safeCount = max(0, totalCabinets)
        return safeCount >= 1000 ? "999+" : String(safeCount)
    }

    public static func formatClusterSummary(
        totalCabinets: Int,
        venueCount: Int,
        unknownInventoryVenueCount: Int
    ) -> String {
        let venueWord = venueCount == 1 ? "venue" : "venues"
        if totalCabinets == 0 && unknownInventoryVenueCount == venueCount {
            return "Unknown cabinets · \(venueCount) \(venueWord)"
        }
        let cabinetWord = totalCabinets == 1 ? "cabinet" : "cabinets"
        let base = "\(totalCabinets) \(cabinetWord) · \(venueCount) \(venueWord)"
        if unknownInventoryVenueCount > 0 {
            return "\(base) (\(unknownInventoryVenueCount) unconfirmed)"
        }
        return base
    }

    public static func computeEffectiveCabinetCount(
        venue: VenueSummary,
        filter: ClusterFilterOptions? = nil
    ) -> EffectiveCabinetResult {
        let selectedGames = Set(normalizeGameSlugs(filter?.gameSlugs ?? []))
        let workingOnly = filter?.workingOnly ?? false
        let verifiedOnly = filter?.verifiedOnly ?? false
        let minCabinets = max(0, filter?.minCabinets ?? 0)
        let statusFilter = filter?.status

        if verifiedOnly && !venue.isVerified {
            return excludedResult(status: .unknown)
        }
        if let statusFilter, !statusFilter.isEmpty, statusFilter != "all", venue.status.rawValue != statusFilter {
            return excludedResult(status: .unknown)
        }

        let allPhysicalSum = venue.games.reduce(0) { $0 + max(0, $1.cabinetCount) }
        let rawTotal = venue.totalCabinetCount.map { max(0, $0) } ?? allPhysicalSum
        let baseStatus = venue.inventoryStatus ?? deriveInventoryStatus(
            totalCabinetCount: rawTotal,
            isVerified: venue.isVerified
        )

        let matchingGames = selectedGames.isEmpty
            ? venue.games
            : venue.games.filter { selectedGames.contains($0.slug.lowercased()) }
        let matchedPhysical = (selectedGames.isEmpty && venue.games.isEmpty)
            ? rawTotal
            : matchingGames.reduce(0) { $0 + max(0, $1.cabinetCount) }
        let matchedWorking = matchingGames.reduce(0) { $0 + max(0, $1.workingCount) }

        return evaluateInclusion(
            InclusionEvalInput(
                hasGameFilter: !selectedGames.isEmpty,
                workingOnly: workingOnly,
                minCabinets: minCabinets,
                baseStatus: baseStatus,
                matchedPhysical: matchedPhysical,
                matchedWorking: matchedWorking
            )
        )
    }

    public static func clusterVenues(_ input: ClusterInput) -> ClusterOutput {
        let effectiveZoom = quantizeZoom(input.zoom)
        let radiusPx = resolveRadiusPx(input.radiusPx)
        let filteredByGames = normalizeGameSlugs(input.filter?.gameSlugs ?? []).sorted(by: compareCodepoints)
        let worldSize = mercatorTileSize * pow(2.0, effectiveZoom)

        let qualifying = input.venues
            .compactMap { projectVenueIfQualifying($0, filter: input.filter, effectiveZoom: effectiveZoom) }
            .sorted { compareCodepoints($0.venue.id, $1.venue.id) }

        let useIndividualMode = effectiveZoom >= individualMinZoom
        let clusters = groupEntries(
            qualifying,
            useIndividualMode: useIndividualMode,
            worldSize: worldSize,
            radiusPx: radiusPx
        )
        let totals = sumQualifyingTotals(qualifying)
        let markers = clusters
            .map { materializeMarker($0, useIndividualMode: useIndividualMode) }
            .sorted { compareCodepoints($0.id, $1.id) }

        let safeTotalInBounds = input.totalInBounds.map { max(0, $0) }
        let truncated = input.truncated || (safeTotalInBounds.map { $0 > input.venues.count } ?? false)

        return ClusterOutput(
            engineVersion: engineVersion,
            zoom: input.zoom.isFinite ? input.zoom : 0.0,
            effectiveZoom: effectiveZoom,
            totalVenues: qualifying.count,
            totalCabinets: totals.cabinets,
            unknownInventoryVenueCount: totals.unknownVenues,
            totalInBounds: safeTotalInBounds,
            truncated: truncated,
            isExhaustive: !truncated,
            filteredByGames: filteredByGames,
            workingOnly: input.filter?.workingOnly ?? false,
            markers: markers
        )
    }
}
