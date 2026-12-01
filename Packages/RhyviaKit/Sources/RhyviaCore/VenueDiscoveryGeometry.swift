import Foundation

public struct ClusterZoomPlan: Equatable, Sendable {
    public let targetLat: Double
    public let targetLng: Double
    public let targetZoom: Double
    public let bounds: ClusterBounds?

    public init(targetLat: Double, targetLng: Double, targetZoom: Double, bounds: ClusterBounds? = nil) {
        self.targetLat = targetLat
        self.targetLng = targetLng
        self.targetZoom = targetZoom
        self.bounds = bounds
    }
}

public struct InventoryStatusDescriptor: Equatable, Sendable {
    public let label: String
    public let isWarning: Bool
    public let isHealthy: Bool

    public init(label: String, isWarning: Bool, isHealthy: Bool) {
        self.label = label
        self.isWarning = isWarning
        self.isHealthy = isHealthy
    }
}

public enum VenueDiscoveryGeometry {
    private static let boundsShiftRatioThreshold = 0.12
    private static let zoomShiftThreshold = 0.6
    private static let clusterZoomMax = 15.5
    private static let clusterZoomStep = 2.0

    public static func haversineDistanceKm(
        lat1: Double,
        lng1: Double,
        lat2: Double,
        lng2: Double
    ) -> Double {
        CabinetClusterEngine.haversineDistanceMeters(
            lat1: lat1,
            lng1: lng1,
            lat2: lat2,
            lng2: lng2
        ) / 1_000.0
    }

    public static func containsPoint(bounds: ViewportBounds, lat: Double, lng: Double) -> Bool {
        guard bounds.isValid, lat.isFinite, lng.isFinite else { return false }
        guard lat >= bounds.minLat && lat <= bounds.maxLat else { return false }
        let spanLng = bounds.maxLng - bounds.minLng
        if spanLng >= 360.0 { return true }
        let normMin = CabinetClusterEngine.normalizeLongitude(bounds.minLng)
        let normMax = CabinetClusterEngine.normalizeLongitude(bounds.maxLng)
        let normLng = CabinetClusterEngine.normalizeLongitude(lng)
        if normMin <= normMax {
            return normLng >= normMin && normLng <= normMax
        }
        return normLng >= normMin || normLng <= normMax
    }

    public static func hasMeaningfulBoundsShift(
        previous: ViewportBounds,
        next: ViewportBounds,
        previousZoom: Double,
        nextZoom: Double
    ) -> Bool {
        if abs(nextZoom - previousZoom) >= zoomShiftThreshold {
            return true
        }
        let prevMeta = boundsCenterMeta(previous)
        let nextMeta = boundsCenterMeta(next)

        let centerLatShift = abs(nextMeta.centerLat - prevMeta.centerLat)
        let rawLngDiff = abs(nextMeta.centerLng - prevMeta.centerLng)
        let centerLngShift = min(rawLngDiff, 360.0 - rawLngDiff)
        let latRatio = centerLatShift / max(prevMeta.latSpan, 0.0005)
        let lngRatio = centerLngShift / max(prevMeta.lngSpan, 0.0005)
        let spanRatioLat = abs(nextMeta.latSpan - prevMeta.latSpan) / max(prevMeta.latSpan, 0.0005)
        let spanRatioLng = abs(nextMeta.lngSpan - prevMeta.lngSpan) / max(prevMeta.lngSpan, 0.0005)

        return max(max(latRatio, lngRatio), max(spanRatioLat, spanRatioLng)) >= boundsShiftRatioThreshold
    }

    public static func computeClusterZoomPlan(
        cluster: GroupClusterMarker,
        currentZoom: Double
    ) -> ClusterZoomPlan {
        let nextZoom = min(clusterZoomMax, max(currentZoom + clusterZoomStep, CabinetClusterEngine.individualMinZoom))
        let latSpan = abs(cluster.bounds.maxLat - cluster.bounds.minLat)
        let lngSpan = abs(cluster.bounds.maxLng - cluster.bounds.minLng)
        let isTinyOrColocated = cluster.isColocated || (latSpan < 0.0004 && lngSpan < 0.0004)
        let isAntimeridian = cluster.bounds.minLng > cluster.bounds.maxLng
        return ClusterZoomPlan(
            targetLat: cluster.lat,
            targetLng: cluster.lng,
            targetZoom: nextZoom,
            bounds: (isTinyOrColocated || isAntimeridian) ? nil : cluster.bounds
        )
    }

    public static func describeInventoryStatus(
        status: InventoryStatus,
        effectiveCount: Int?
    ) -> InventoryStatusDescriptor {
        switch status {
        case .unknown:
            return InventoryStatusDescriptor(label: "Inventory unconfirmed", isWarning: true, isHealthy: false)
        case .zeroConfirmed:
            return InventoryStatusDescriptor(
                label: "Confirmed 0 cabinets (verified)",
                isWarning: false,
                isHealthy: false
            )
        case .confirmed:
            let count = effectiveCount ?? 0
            let word = count == 1 ? "cabinet" : "cabinets"
            return InventoryStatusDescriptor(
                label: "\(count) confirmed \(word)",
                isWarning: false,
                isHealthy: true
            )
        }
    }

    public static func formatFreshnessTimestamp(_ isoString: String?) -> String? {
        guard let raw = isoString?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let parsed = formatter.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
        guard let date = parsed else {
            return String(raw.prefix(10))
        }
        let display = DateFormatter()
        display.locale = Locale(identifier: "en_US_POSIX")
        display.timeZone = TimeZone(secondsFromGMT: 0)
        display.dateFormat = "yyyy-MM-dd"
        return display.string(from: date)
    }

    public static func formatDistanceCompact(_ distanceKm: Double) -> String {
        guard distanceKm.isFinite, distanceKm >= 0.0 else { return "" }
        if distanceKm < 1.0 {
            let meters = max(10, Int((distanceKm * 1_000.0).rounded()))
            return "\(meters) m"
        }
        if distanceKm < 10.0 {
            let tenths = (distanceKm * 10.0).rounded() / 10.0
            return String(format: "%.1f km", tenths)
        }
        return "\(Int(distanceKm.rounded())) km"
    }

    private struct BoundsCenterMeta {
        let centerLat: Double
        let centerLng: Double
        let latSpan: Double
        let lngSpan: Double
    }

    private static func boundsCenterMeta(_ bounds: ViewportBounds) -> BoundsCenterMeta {
        let latSpan = abs(bounds.maxLat - bounds.minLat)
        let normMin = CabinetClusterEngine.normalizeLongitude(bounds.minLng)
        let normMax = CabinetClusterEngine.normalizeLongitude(bounds.maxLng)
        let rawSpan = bounds.maxLng - bounds.minLng
        let lngSpan: Double
        let centerLng: Double
        if rawSpan >= 360.0 {
            lngSpan = 360.0
            centerLng = 0.0
        } else if normMin <= normMax {
            lngSpan = normMax - normMin
            centerLng = (normMin + normMax) / 2.0
        } else {
            lngSpan = (180.0 - normMin) + (normMax + 180.0)
            centerLng = CabinetClusterEngine.normalizeLongitude(normMin + lngSpan / 2.0)
        }
        return BoundsCenterMeta(
            centerLat: (bounds.minLat + bounds.maxLat) / 2.0,
            centerLng: centerLng,
            latSpan: latSpan,
            lngSpan: lngSpan
        )
    }
}
