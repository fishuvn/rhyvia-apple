import Foundation
import RhyviaCore

extension VenueDiscoveryStore {
    public func loadInitialMetadataIfNeeded() async {
        guard !didLoadMapStyles else { return }
        didLoadMapStyles = true
        mapStyles = await repository.loadMapStyles()
    }

    public func applyMapStyles(_ styles: MobileMetaResponse.MapStylesConfig) {
        didLoadMapStyles = true
        mapStyles = styles
    }

    public func onViewportChanged(_ snapshot: MapViewportSnapshot) {
        debounceTask?.cancel()
        if viewportDebounceNanoseconds == 0 || !snapshot.userInitiated {
            applyViewportSnapshot(snapshot)
        } else {
            let delayNanos = viewportDebounceNanoseconds
            debounceTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: delayNanos)
                guard !Task.isCancelled else { return }
                self?.applyViewportSnapshot(snapshot)
            }
        }
    }

    public func searchThisArea() {
        let viewport = liveViewport ?? MapViewportSnapshot(
            bounds: Self.defaultWorldBounds,
            zoom: Self.defaultZoom,
            userInitiated: false
        )
        searchMode = .bounds
        searchedViewport = viewport
        areaDirty = false
        selectedClusterID = nil
        recomputeClustering()
        triggerActiveSearch()
    }

    public func refresh() {
        if searchedViewport == nil && searchMode == .bounds {
            searchThisArea()
        } else {
            triggerActiveSearch()
        }
    }

    public func locateMeOnce() {
        guard !isLocating else { return }
        isLocating = true
        locationNotice = nil
        activeLocationTask?.cancel()
        activeLocationTask = Task { [weak self] in
            guard let self else { return }
            let result = await locationProvider.requestCurrentLocation()
            guard !Task.isCancelled else { return }
            isLocating = false
            applyLocationResult(result)
        }
    }

    public func returnToUserLocation() {
        guard let fix = userLocation else { return }
        cameraNonce += 1
        cameraCommand = MapCameraCommand(lat: fix.lat, lng: fix.lng, zoom: Self.locateZoom, nonce: cameraNonce)
    }

    public func toggleGameFilter(_ slug: String) {
        let normalized = slug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return }
        if selectedGameSlugs.contains(normalized) {
            selectedGameSlugs.removeAll { $0 == normalized }
        } else {
            selectedGameSlugs.append(normalized)
        }
        onFiltersMutated()
    }

    public func toggleVerifiedOnly() {
        verifiedOnly.toggle()
        onFiltersMutated()
    }

    public func toggleWorkingOnly() {
        workingOnly.toggle()
        onFiltersMutated()
    }

    public func updateMinCabinets(_ count: Int) {
        minCabinets = max(0, count)
        onFiltersMutated()
    }

    public func updateStatusFilter(_ filter: VenueStatusFilter) {
        statusFilter = filter
        onFiltersMutated()
    }

    public func clearAllFilters() {
        selectedGameSlugs = []
        verifiedOnly = false
        workingOnly = false
        minCabinets = 0
        statusFilter = .openAndTempClosed
        keywordQuery = ""
        onFiltersMutated()
    }

    public func selectMarker(_ marker: ClusterMarker?) {
        switch marker {
        case .venue(let venueMarker):
            selectedVenueID = venueMarker.venueId
            selectedClusterID = nil
        case .cluster(let clusterMarker):
            selectedClusterID = clusterMarker.id
            selectedVenueID = nil
        case nil:
            selectedVenueID = nil
            selectedClusterID = nil
        }
    }

    public func selectVenue(_ venue: VenueSummary, focusCamera: Bool) {
        selectedVenueID = venue.id
        selectedClusterID = nil
        if focusCamera {
            let currentZoom = liveViewport?.zoom ?? Self.defaultZoom
            cameraNonce += 1
            cameraCommand = MapCameraCommand(
                lat: venue.lat,
                lng: venue.lng,
                zoom: max(currentZoom, Self.venueFocusZoom),
                nonce: cameraNonce
            )
        }
    }

    public func zoomIntoCluster(_ cluster: GroupClusterMarker) {
        let currentZoom = liveViewport?.zoom ?? Self.defaultZoom
        let plan = VenueDiscoveryGeometry.computeClusterZoomPlan(cluster: cluster, currentZoom: currentZoom)
        selectedClusterID = nil
        cameraNonce += 1
        cameraCommand = MapCameraCommand(
            lat: plan.targetLat,
            lng: plan.targetLng,
            zoom: plan.targetZoom,
            bounds: plan.bounds,
            nonce: cameraNonce
        )
    }

    public func dismissPreview() {
        selectedVenueID = nil
        selectedClusterID = nil
    }

    public func openVenueDetail(slug: String, forceRefresh: Bool = false) {
        activeDetailTask?.cancel()
        detailSequence += 1
        let sequence = detailSequence
        detailPresentation = VenueDetailPresentation(slug: slug, phase: .loading)

        activeDetailTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await repository.loadVenueDetail(slug: slug, forceRefresh: forceRefresh)
                guard !Task.isCancelled, sequence == detailSequence else { return }
                applyDetailResult(slug: slug, result: result)
            } catch is CancellationError {
                return
            } catch {
                guard sequence == detailSequence else { return }
                detailPresentation = VenueDetailPresentation(
                    slug: slug,
                    phase: .error(AppError(code: .unavailable, message: error.localizedDescription, retryable: true))
                )
            }
        }
    }

    public func closeVenueDetail() {
        activeDetailTask?.cancel()
        detailSequence += 1
        detailPresentation = nil
    }

    public func handleSceneDidBecomeBackground() {
        debounceTask?.cancel()
        activeSearchTask?.cancel()
    }

    public func awaitActiveSearchForTesting() async {
        await activeSearchTask?.value
    }

    public func awaitActiveDetailForTesting() async {
        await activeDetailTask?.value
    }

    public func awaitActiveLocationForTesting() async {
        await activeLocationTask?.value
    }
}
