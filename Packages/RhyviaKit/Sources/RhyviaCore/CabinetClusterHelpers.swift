import Foundation

extension CabinetClusterEngine {
    struct InclusionEvalInput {
        let hasGameFilter: Bool
        let workingOnly: Bool
        let minCabinets: Int
        let baseStatus: InventoryStatus
        let matchedPhysical: Int
        let matchedWorking: Int
    }

    struct ProjectedEntry {
        let venue: VenueSummary
        let normLat: Double
        let normLng: Double
        let mercX: Double
        let mercY: Double
        let effectiveCount: Int?
        let workingCount: Int
        let inventoryStatus: InventoryStatus
    }

    struct InternalCluster {
        let anchorX: Double
        let anchorY: Double
        let anchorLat: Double
        let anchorLng: Double
        var members: [ProjectedEntry]
    }

    struct CentroidResult {
        let lat: Double
        let lng: Double
        let bounds: ClusterBounds
    }

    static func compareCodepoints(_ lhs: String, _ rhs: String) -> Bool {
        lhs.utf16.lexicographicallyPrecedes(rhs.utf16)
    }

    static func resolveRadiusPx(_ customRadius: Double?) -> Double {
        if let customRadius, customRadius.isFinite, customRadius > 0 {
            return customRadius
        }
        return clusterPixelRadius
    }

    static func excludedResult(status: InventoryStatus) -> EffectiveCabinetResult {
        EffectiveCabinetResult(included: false, effectiveCount: 0, workingCount: 0, inventoryStatus: status)
    }

    static func normalizeGameSlugs(_ slugs: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for raw in slugs {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !trimmed.isEmpty, seen.insert(trimmed).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    static func evaluateInclusion(_ input: InclusionEvalInput) -> EffectiveCabinetResult {
        if input.hasGameFilter {
            let active = input.workingOnly ? input.matchedWorking : input.matchedPhysical
            return evaluateConfirmedThreshold(
                activeCount: active,
                workingCount: input.matchedWorking,
                minCabinets: input.minCabinets,
                fallbackStatus: input.baseStatus
            )
        }
        if input.workingOnly {
            return evaluateConfirmedThreshold(
                activeCount: input.matchedWorking,
                workingCount: input.matchedWorking,
                minCabinets: input.minCabinets,
                fallbackStatus: input.baseStatus
            )
        }
        if input.baseStatus == .unknown {
            return EffectiveCabinetResult(
                included: input.minCabinets == 0,
                effectiveCount: nil,
                workingCount: 0,
                inventoryStatus: .unknown
            )
        }
        guard input.matchedPhysical >= input.minCabinets else {
            return excludedResult(status: input.baseStatus)
        }
        return EffectiveCabinetResult(
            included: true,
            effectiveCount: input.matchedPhysical,
            workingCount: input.matchedWorking,
            inventoryStatus: input.baseStatus
        )
    }

    static func evaluateConfirmedThreshold(
        activeCount: Int,
        workingCount: Int,
        minCabinets: Int,
        fallbackStatus: InventoryStatus
    ) -> EffectiveCabinetResult {
        guard activeCount > 0, activeCount >= minCabinets else {
            return excludedResult(status: fallbackStatus)
        }
        return EffectiveCabinetResult(
            included: true,
            effectiveCount: activeCount,
            workingCount: workingCount,
            inventoryStatus: .confirmed
        )
    }

    static func sumQualifyingTotals(_ entries: [ProjectedEntry]) -> (cabinets: Int, unknownVenues: Int) {
        var cabinets = 0
        var unknownVenues = 0
        for entry in entries {
            if entry.inventoryStatus == .unknown {
                unknownVenues += 1
            } else if let effectiveCount = entry.effectiveCount {
                cabinets += effectiveCount
            }
        }
        return (cabinets, unknownVenues)
    }

    static func projectVenueIfQualifying(
        _ venue: VenueSummary,
        filter: ClusterFilterOptions?,
        effectiveZoom: Double
    ) -> ProjectedEntry? {
        guard venue.lat.isFinite, venue.lng.isFinite, venue.lat >= -90.0, venue.lat <= 90.0 else {
            return nil
        }
        let evaluated = computeEffectiveCabinetCount(venue: venue, filter: filter)
        guard evaluated.included else { return nil }
        let normLat = min(max(venue.lat, -90.0), 90.0)
        let normLng = normalizeLongitude(venue.lng)
        let projected = projectWebMercator(lat: normLat, lng: normLng, zoom: effectiveZoom)
        return ProjectedEntry(
            venue: venue,
            normLat: normLat,
            normLng: normLng,
            mercX: projected.pixelX,
            mercY: projected.pixelY,
            effectiveCount: evaluated.effectiveCount,
            workingCount: evaluated.workingCount,
            inventoryStatus: evaluated.inventoryStatus
        )
    }

    static func groupEntries(
        _ entries: [ProjectedEntry],
        useIndividualMode: Bool,
        worldSize: Double,
        radiusPx: Double
    ) -> [InternalCluster] {
        var clusters: [InternalCluster] = []
        for entry in entries {
            if let bestIndex = findClosestClusterIndex(
                clusters: clusters,
                entry: entry,
                useIndividualMode: useIndividualMode,
                worldSize: worldSize,
                radiusPx: radiusPx
            ) {
                clusters[bestIndex].members.append(entry)
            } else {
                clusters.append(
                    InternalCluster(
                        anchorX: entry.mercX,
                        anchorY: entry.mercY,
                        anchorLat: entry.normLat,
                        anchorLng: entry.normLng,
                        members: [entry]
                    )
                )
            }
        }
        return clusters
    }

    static func findClosestClusterIndex(
        clusters: [InternalCluster],
        entry: ProjectedEntry,
        useIndividualMode: Bool,
        worldSize: Double,
        radiusPx: Double
    ) -> Int? {
        var bestIndex: Int?
        var bestDistance = Double.infinity
        let maxDistance = useIndividualMode ? colocatedDistanceMeters : radiusPx

        for (index, cluster) in clusters.enumerated() {
            let distance: Double
            if useIndividualMode {
                distance = haversineDistanceMeters(
                    lat1: entry.normLat,
                    lng1: entry.normLng,
                    lat2: cluster.anchorLat,
                    lng2: cluster.anchorLng
                )
            } else {
                let rawDeltaX = abs(entry.mercX - cluster.anchorX)
                let deltaX = min(rawDeltaX, worldSize - rawDeltaX)
                distance = hypot(deltaX, abs(entry.mercY - cluster.anchorY))
            }
            if distance <= maxDistance && distance < bestDistance {
                bestDistance = distance
                bestIndex = index
            }
        }
        return bestIndex
    }

    static func materializeMarker(_ cluster: InternalCluster, useIndividualMode: Bool) -> ClusterMarker {
        if cluster.members.count == 1, let single = cluster.members.first {
            return .venue(
                VenueClusterMarker(
                    id: "venue:\(single.venue.id)",
                    venueId: single.venue.id,
                    slug: single.venue.slug,
                    name: single.venue.name,
                    lat: roundCoord(single.normLat),
                    lng: roundCoord(single.normLng),
                    cabinetCount: single.effectiveCount,
                    workingCount: single.workingCount,
                    inventoryStatus: single.inventoryStatus,
                    badgeLabel: formatCabinetBadge(
                        count: single.effectiveCount,
                        inventoryStatus: single.inventoryStatus
                    ),
                    isVerified: single.venue.isVerified,
                    openReportsCount: single.venue.openReportsCount
                )
            )
        }
        return .cluster(buildGroupClusterMarker(cluster, useIndividualMode: useIndividualMode))
    }

    static func buildGroupClusterMarker(
        _ cluster: InternalCluster,
        useIndividualMode: Bool
    ) -> GroupClusterMarker {
        let memberIDs = cluster.members.map(\.venue.id)
        let totals = sumQualifyingTotals(cluster.members)
        let allColocated = useIndividualMode || areAllMembersColocated(cluster)
        let centroid = computeClusterCentroidAndBounds(cluster.members)
        return GroupClusterMarker(
            id: "cluster:\(fnv1a32Hex(memberIDs.joined(separator: ",")))",
            lat: centroid.lat,
            lng: centroid.lng,
            totalCabinets: totals.cabinets,
            venueCount: cluster.members.count,
            unknownInventoryVenueCount: totals.unknownVenues,
            badgeLabel: formatClusterBadge(
                totalCabinets: totals.cabinets,
                unknownInventoryVenueCount: totals.unknownVenues,
                venueCount: cluster.members.count
            ),
            summaryLabel: formatClusterSummary(
                totalCabinets: totals.cabinets,
                venueCount: cluster.members.count,
                unknownInventoryVenueCount: totals.unknownVenues
            ),
            isColocated: allColocated,
            bounds: centroid.bounds,
            memberVenueIds: memberIDs
        )
    }

    static func areAllMembersColocated(_ cluster: InternalCluster) -> Bool {
        cluster.members.allSatisfy { member in
            haversineDistanceMeters(
                lat1: member.normLat,
                lng1: member.normLng,
                lat2: cluster.anchorLat,
                lng2: cluster.anchorLng
            ) <= colocatedDistanceMeters
        }
    }

    struct LongitudeStats {
        let meanLng: Double
        let minLng: Double
        let maxLng: Double
    }

    static func computeClusterCentroidAndBounds(_ members: [ProjectedEntry]) -> CentroidResult {
        var latSum = 0.0
        var minLat = Double.infinity
        var maxLat = -Double.infinity
        var rawMinLng = Double.infinity
        var rawMaxLng = -Double.infinity

        for member in members {
            latSum += member.normLat
            minLat = min(minLat, member.normLat)
            maxLat = max(maxLat, member.normLat)
            rawMinLng = min(rawMinLng, member.normLng)
            rawMaxLng = max(rawMaxLng, member.normLng)
        }

        let meanLat = latSum / Double(members.count)
        let lngStats = (rawMaxLng - rawMinLng > 180.0)
            ? computeAntimeridianLngStats(members, rawMinLng: rawMinLng, rawMaxLng: rawMaxLng)
            : LongitudeStats(
                meanLng: members.reduce(0.0) { $0 + $1.normLng } / Double(members.count),
                minLng: rawMinLng,
                maxLng: rawMaxLng
            )

        return CentroidResult(
            lat: roundCoord(meanLat),
            lng: roundCoord(lngStats.meanLng),
            bounds: ClusterBounds(
                minLat: roundCoord(minLat),
                minLng: roundCoord(lngStats.minLng),
                maxLat: roundCoord(maxLat),
                maxLng: roundCoord(lngStats.maxLng)
            )
        )
    }

    static func computeAntimeridianLngStats(
        _ members: [ProjectedEntry],
        rawMinLng: Double,
        rawMaxLng: Double
    ) -> LongitudeStats {
        var sinSum = 0.0
        var cosSum = 0.0
        var westMin = Double.infinity
        var eastMax = -Double.infinity

        for member in members {
            let rad = (member.normLng * .pi) / 180.0
            sinSum += sin(rad)
            cosSum += cos(rad)
            if member.normLng >= 0.0 {
                westMin = min(westMin, member.normLng)
            } else {
                eastMax = max(eastMax, member.normLng)
            }
        }

        let meanLng = normalizeLongitude((atan2(sinSum, cosSum) * 180.0) / .pi)
        return LongitudeStats(
            meanLng: meanLng,
            minLng: westMin.isFinite ? westMin : rawMinLng,
            maxLng: eastMax.isFinite ? eastMax : rawMaxLng
        )
    }
}
