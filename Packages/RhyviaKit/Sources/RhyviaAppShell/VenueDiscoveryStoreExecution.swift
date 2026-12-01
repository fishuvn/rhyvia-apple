import Foundation
import RhyviaCore

extension VenueDiscoveryStore {
    enum PendingSearchRequest: Sendable {
        case bounds(VenueBoundsQuery)
        case nearby(VenueNearbyQuery)
    }

    func applyViewportSnapshot(_ snapshot: MapViewportSnapshot) {
        let previousSearched = searchedViewport
        if previousSearched == nil || (!snapshot.userInitiated && searchMode == .bounds) {
            liveViewport = snapshot
            searchedViewport = snapshot
            areaDirty = false
            recomputeClustering()
            triggerActiveSearch()
            return
        }

        let shouldMarkDirty: Bool
        if snapshot.userInitiated, let prev = previousSearched {
            shouldMarkDirty = VenueDiscoveryGeometry.hasMeaningfulBoundsShift(
                previous: prev.bounds,
                next: snapshot.bounds,
                previousZoom: prev.zoom,
                nextZoom: snapshot.zoom
            )
        } else {
            shouldMarkDirty = false
        }
        liveViewport = snapshot
        areaDirty = areaDirty || shouldMarkDirty
        recomputeClustering()
    }

    func onFiltersMutated() {
        selectedClusterID = nil
        recomputeClustering()
        triggerActiveSearch()
    }

    func applyLocationResult(_ result: LocationFixResult) {
        switch result {
        case .success(let fix):
            userLocation = fix
            locationNotice = nil
            searchMode = .nearby
            areaDirty = false
            cameraNonce += 1
            cameraCommand = MapCameraCommand(lat: fix.lat, lng: fix.lng, zoom: Self.locateZoom, nonce: cameraNonce)
            recomputeClustering()
            triggerActiveSearch()
        case .permissionDenied:
            locationNotice = "Location permission denied. Pan the map manually or enable When In Use in Settings."
        case .providerDisabled:
            locationNotice = "Location services are disabled. Pan the map manually to browse arcades."
        case .unavailable(let message):
            locationNotice = message
        }
    }

    func triggerActiveSearch() {
        activeSearchTask?.cancel()
        searchSequence += 1
        let sequence = searchSequence
        isLoading = true
        error = nil

        let request = makeSearchRequest()
        activeSearchTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await executeSearchRequest(request)
                guard !Task.isCancelled, sequence == searchSequence else { return }
                applyListResult(result)
            } catch is CancellationError {
                return
            } catch {
                guard sequence == searchSequence else { return }
                applyListResult(
                    .failure(AppError(code: .unavailable, message: error.localizedDescription, retryable: true))
                )
            }
        }
    }

    func makeSearchRequest() -> PendingSearchRequest {
        if searchMode == .nearby, let fix = userLocation {
            return .nearby(
                VenueNearbyQuery(
                    lat: fix.lat,
                    lng: fix.lng,
                    radiusKm: radiusKm,
                    gameSlugs: selectedGameSlugs,
                    verifiedOnly: verifiedOnly,
                    workingOnly: workingOnly,
                    minCabinets: minCabinets,
                    statusFilter: statusFilter,
                    keyword: keywordQuery
                )
            )
        }
        let bounds = searchedViewport?.bounds ?? liveViewport?.bounds ?? Self.defaultWorldBounds
        return .bounds(
            VenueBoundsQuery(
                bounds: bounds,
                gameSlugs: selectedGameSlugs,
                verifiedOnly: verifiedOnly,
                workingOnly: workingOnly,
                minCabinets: minCabinets,
                statusFilter: statusFilter,
                keyword: keywordQuery
            )
        )
    }

    func executeSearchRequest(_ request: PendingSearchRequest) async throws -> VenueListLoadResult {
        switch request {
        case .bounds(let query):
            return try await repository.loadVenuesInBounds(query)
        case .nearby(let query):
            return try await repository.loadNearbyVenues(query)
        }
    }

    func applyListResult(_ result: VenueListLoadResult) {
        isLoading = false
        hasLoadedOnce = true
        switch result {
        case .live(let venues, let total, let isTruncated, _, _):
            rawVenues = venues
            totalInBounds = total
            truncated = isTruncated
            isUnconfigured = false
            isOfflineFallback = false
            isStaleData = false
            statusNotice = nil
            error = nil
            recomputeClustering()
        case .cached(let venues, _, let stale, let offline, let notice):
            rawVenues = venues
            totalInBounds = nil
            truncated = false
            isUnconfigured = false
            isOfflineFallback = offline
            isStaleData = stale
            statusNotice = notice
            error = nil
            recomputeClustering()
        case .unconfigured:
            rawVenues = []
            totalInBounds = nil
            truncated = false
            isUnconfigured = true
            isOfflineFallback = false
            isStaleData = false
            statusNotice = nil
            error = nil
            recomputeClustering()
        case .failure(let appError):
            error = appError
            if !rawVenues.isEmpty {
                isStaleData = true
                statusNotice = appError.code == .rateLimited
                    ? "Rate limited — showing previously loaded venues."
                    : "Showing previously loaded venues (stale)."
            }
        }
    }

    func applyDetailResult(slug: String, result: VenueDetailLoadResult) {
        switch result {
        case .live(let detail, _):
            detailPresentation = VenueDetailPresentation(
                slug: slug,
                phase: .loaded(detail: detail, isStale: false, notice: nil)
            )
        case .cached(let detail, _, let isStale, let notice):
            detailPresentation = VenueDetailPresentation(
                slug: slug,
                phase: .loaded(detail: detail, isStale: isStale, notice: notice)
            )
        case .failure(let appError):
            detailPresentation = VenueDetailPresentation(slug: slug, phase: .error(appError))
        }
    }

    func recomputeClustering() {
        let filter = activeFilterOptions
        let userLoc = userLocation
        let statusScopedVenues = statusFilter == .openAndTempClosed
            ? rawVenues.filter { $0.status != .permanentlyClosed }
            : rawVenues
        var filtered: [VenueSummary] = statusScopedVenues
            .filter { CabinetClusterEngine.computeEffectiveCabinetCount(venue: $0, filter: filter).included }
            .map { venue in
                guard let fix = userLoc else { return venue.withDistanceKm(nil) }
                if let existingDist = venue.distanceKm, existingDist.isFinite { return venue }
                let dist = VenueDiscoveryGeometry.haversineDistanceKm(
                    lat1: fix.lat,
                    lng1: fix.lng,
                    lat2: venue.lat,
                    lng2: venue.lng
                )
                return venue.withDistanceKm(dist)
            }
        if userLoc != nil {
            filtered.sort { lhs, rhs in
                let leftDist = lhs.distanceKm ?? Double.infinity
                let rightDist = rhs.distanceKm ?? Double.infinity
                if leftDist != rightDist { return leftDist < rightDist }
                return lhs.name < rhs.name
            }
        }
        qualifyingVenues = filtered

        let zoom = liveViewport?.zoom ?? searchedViewport?.zoom ?? Self.defaultZoom
        clusterOutput = CabinetClusterEngine.clusterVenues(
            ClusterInput(
                venues: statusScopedVenues,
                zoom: zoom,
                filter: filter,
                totalInBounds: totalInBounds,
                truncated: truncated
            )
        )
        if let venueID = selectedVenueID, !filtered.contains(where: { $0.id == venueID }) {
            selectedVenueID = nil
        }
        if let clusterID = selectedClusterID {
            let stillExists = clusterOutput.markers.contains { marker in
                if case .cluster(let group) = marker { return group.id == clusterID }
                return false
            }
            if !stillExists { selectedClusterID = nil }
        }
    }
}
