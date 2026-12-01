import SwiftUI
import RhyviaCore
import RhyviaDesignSystem

public struct VenueFilterStripView: View {
    private static let minCabinetChoices = [0, 2, 5, 10]
    private let store: VenueDiscoveryStore
    private let games: [Game]

    public init(store: VenueDiscoveryStore, games: [Game]) {
        self.store = store
        self.games = games
    }

    public var body: some View {
        VStack(spacing: 6) {
            gameChipsRow
            inventoryChipsRow
        }
        .padding(.vertical, 6)
    }

    private var gameChipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(games) { game in
                    let isSelected = store.selectedGameSlugs.contains(game.slug.lowercased())
                    FilterChipButton(
                        title: game.shortName,
                        isSelected: isSelected,
                        systemImage: isSelected ? "checkmark" : nil
                    ) {
                        store.toggleGameFilter(game.slug)
                    }
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private var inventoryChipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                FilterChipButton(
                    title: "Verified only",
                    isSelected: store.verifiedOnly,
                    systemImage: store.verifiedOnly ? "checkmark.seal.fill" : "checkmark.seal"
                ) {
                    store.toggleVerifiedOnly()
                }
                FilterChipButton(
                    title: "Working only",
                    isSelected: store.workingOnly,
                    systemImage: store.workingOnly ? "wrench.and.screwdriver.fill" : "wrench"
                ) {
                    store.toggleWorkingOnly()
                }
                let nextMin = nextMinCabinetChoice(current: store.minCabinets)
                FilterChipButton(
                    title: store.minCabinets > 0 ? "\(store.minCabinets)+ cabs" : "Min cabs",
                    isSelected: store.minCabinets > 0,
                    systemImage: nil
                ) {
                    store.updateMinCabinets(nextMin)
                }
                let nextStatus = nextStatusChoice(current: store.statusFilter)
                FilterChipButton(
                    title: store.statusFilter.label,
                    isSelected: store.statusFilter != .openAndTempClosed,
                    systemImage: nil
                ) {
                    store.updateStatusFilter(nextStatus)
                }
                if store.hasActiveFilters {
                    Button("Clear filters") {
                        store.clearAllFilters()
                    }
                    .font(.caption.weight(.semibold))
                    .frame(minHeight: 36)
                    .padding(.horizontal, 8)
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private func nextMinCabinetChoice(current: Int) -> Int {
        let choices = Self.minCabinetChoices
        guard let index = choices.firstIndex(of: current) else { return 0 }
        return choices[(index + 1) % choices.count]
    }

    private func nextStatusChoice(current: VenueStatusFilter) -> VenueStatusFilter {
        let allCases = VenueStatusFilter.allCases
        guard let index = allCases.firstIndex(of: current) else { return .openAndTempClosed }
        return allCases[(index + 1) % allCases.count]
    }
}

private struct FilterChipButton: View {
    let title: String
    let isSelected: Bool
    let systemImage: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption2)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.caption.weight(.medium))
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .background(
                isSelected ? RhyviaColor.terracotta : Color.secondary.opacity(0.14),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

public struct VenueStatusBannersView: View {
    private let store: VenueDiscoveryStore

    public init(store: VenueDiscoveryStore) {
        self.store = store
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if store.isUnconfigured {
                StatusPill(
                    label: "Backend environment unconfigured — live venue search disabled",
                    tone: .warning
                )
            }
            if store.truncated {
                let totalNote = store.totalInBounds.map { " of \($0)" } ?? ""
                StatusPill(
                    label: "Showing \(store.rawVenues.count)\(totalNote) venues — zoom in to load all",
                    tone: .warning
                )
            }
            if store.isStaleData || store.isOfflineFallback {
                StatusPill(
                    label: store.statusNotice ?? "Showing stale cached venues",
                    tone: .warning
                )
            }
            if let notice = store.locationNotice {
                StatusPill(label: notice, tone: .warning)
            }
            if let error = store.error {
                errorBannerRow(error)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
    }

    private func errorBannerRow(_ error: AppError) -> some View {
        let label: String
        if error.code == .rateLimited {
            let wait = error.retryAfterSeconds.map { " Retry in \($0)s." } ?? ""
            label = "Rate limit reached (429).\(wait)"
        } else {
            label = error.message
        }
        return HStack {
            StatusPill(label: label, tone: .critical)
            Spacer()
            Button("Retry") {
                store.refresh()
            }
            .font(.caption.weight(.semibold))
            .frame(minHeight: 36)
        }
    }
}

public struct VenueListPanelView: View {
    private let store: VenueDiscoveryStore
    private let activeGameNames: [String]

    public init(store: VenueDiscoveryStore, activeGameNames: [String]) {
        self.store = store
        self.activeGameNames = activeGameNames
    }

    public var body: some View {
        Group {
            if store.isUnconfigured {
                emptyCard(
                    title: "Venue discovery not configured",
                    message: "Configure RHYVIA backend environment to query live arcade venues.",
                    actionTitle: nil,
                    action: nil
                )
            } else if store.isLoading && !store.hasLoadedOnce {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Loading nearby arcades...")
                        .font(.subheadline)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else if store.qualifyingVenues.isEmpty {
                emptyResultsCard
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(store.qualifyingVenues) { venue in
                            VenueListRowView(venue: venue, store: store)
                        }
                    }
                    .padding(12)
                }
            }
        }
    }

    private var emptyResultsCard: some View {
        if let error = store.error {
            return emptyCard(
                title: "Unable to load venues",
                message: error.message,
                actionTitle: "Retry"
            ) {
                store.refresh()
            }
        }
        let title: String
        if !activeGameNames.isEmpty {
            title = "No venues matching \(activeGameNames.joined(separator: ", "))"
        } else if store.searchMode == .nearby {
            title = "No nearby venues found"
        } else {
            title = "No venues in this area yet"
        }
        return emptyCard(
            title: title,
            message: "Pan the map or clear active game and cabinet filters to see more arcades.",
            actionTitle: store.hasActiveFilters ? "Clear filters" : nil
        ) {
            store.clearAllFilters()
        }
    }

    private func emptyCard(
        title: String,
        message: String,
        actionTitle: String?,
        action: (() -> Void)?
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(RhyviaColor.terracotta)
                    .frame(minHeight: 44)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct VenueListRowView: View {
    let venue: VenueSummary
    let store: VenueDiscoveryStore

    var body: some View {
        let isSelected = store.selectedVenueID == venue.id
        let eval = CabinetClusterEngine.computeEffectiveCabinetCount(
            venue: venue,
            filter: store.activeFilterOptions
        )
        let badge = CabinetClusterEngine.formatCabinetBadge(
            count: eval.effectiveCount,
            inventoryStatus: eval.inventoryStatus
        )
        let invDesc = VenueDiscoveryGeometry.describeInventoryStatus(
            status: eval.inventoryStatus,
            effectiveCount: eval.effectiveCount
        )

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                CabinetCountBadgeView(
                    badgeLabel: badge,
                    inventoryStatus: eval.inventoryStatus,
                    isSelected: isSelected
                )
                VStack(alignment: .leading, spacing: 3) {
                    Text(venue.name)
                        .font(.headline)
                    Text("\(venue.city), \(venue.countryCode) · \(venue.address)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Text(invDesc.label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(RhyviaColor.terracotta)
                }
                Spacer()
                if store.userLocation != nil, let dist = venue.distanceKm, dist.isFinite {
                    Text(VenueDiscoveryGeometry.formatDistanceCompact(dist))
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(RhyviaColor.cobalt)
                }
            }
            if venue.verifiedAt != nil || venue.lastInventoryConfirmedAt != nil {
                VenueFreshnessRowsView(
                    verifiedAt: venue.verifiedAt,
                    inventoryConfirmedAt: venue.lastInventoryConfirmedAt
                )
            }
            HStack(spacing: 8) {
                Button {
                    store.selectVenue(venue, focusCamera: true)
                    store.viewMode = .map
                } label: {
                    Label("Focus on map", systemImage: "mappin.and.ellipse")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                Button {
                    store.openVenueDetail(slug: venue.slug, forceRefresh: false)
                } label: {
                    Text("Details")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(RhyviaColor.terracotta)
            }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(isSelected ? RhyviaColor.cobalt : Color.clear, lineWidth: 2)
        )
    }
}
