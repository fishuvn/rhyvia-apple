import SwiftUI
import RhyviaCore
import RhyviaDesignSystem

public struct CabinetCountBadgeView: View {
    private let badgeLabel: String
    private let inventoryStatus: InventoryStatus
    private let isSelected: Bool
    private let isCluster: Bool

    public init(
        badgeLabel: String,
        inventoryStatus: InventoryStatus,
        isSelected: Bool = false,
        isCluster: Bool = false
    ) {
        self.badgeLabel = badgeLabel
        self.inventoryStatus = inventoryStatus
        self.isSelected = isSelected
        self.isCluster = isCluster
    }

    private var backgroundColor: Color {
        if isSelected { return RhyviaColor.cobalt }
        if isCluster { return Color.primary }
        switch inventoryStatus {
        case .confirmed: return RhyviaColor.terracotta
        case .zeroConfirmed: return Color.secondary.opacity(0.22)
        case .unknown: return RhyviaColor.amber.opacity(0.2)
        }
    }

    private var foregroundColor: Color {
        if isSelected { return Color.white }
        if isCluster { return Color(white: 0.98) }
        switch inventoryStatus {
        case .confirmed: return Color.white
        case .zeroConfirmed: return Color.primary
        case .unknown: return RhyviaColor.amber
        }
    }

    private var unitLabel: String {
        (inventoryStatus == .unknown && badgeLabel == "?") ? "UNK" : "CABS"
    }

    private var voiceOverLabel: String {
        badgeLabel == "?" ? "Inventory unconfirmed" : "\(badgeLabel) cabinets"
    }

    public var body: some View {
        VStack(spacing: 1) {
            Text(badgeLabel)
                .font(.headline.monospacedDigit().bold())
                .lineLimit(1)
            Text(unitLabel)
                .font(.caption2.monospaced().weight(.semibold))
                .opacity(0.85)
        }
        .foregroundStyle(foregroundColor)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(minWidth: 48, minHeight: 48)
        .background(backgroundColor, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(voiceOverLabel)
    }
}

public struct VenueFreshnessRowsView: View {
    private let verifiedAt: String?
    private let inventoryConfirmedAt: String?

    public init(verifiedAt: String?, inventoryConfirmedAt: String?) {
        self.verifiedAt = verifiedAt
        self.inventoryConfirmedAt = inventoryConfirmedAt
    }

    public var body: some View {
        let verifiedText = VenueDiscoveryGeometry.formatFreshnessTimestamp(verifiedAt)
        let confirmedText = VenueDiscoveryGeometry.formatFreshnessTimestamp(inventoryConfirmedAt)
        VStack(spacing: 4) {
            HStack {
                Text("Moderator verified")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(verifiedText ?? "Not yet verified")
                    .font(.caption.monospacedDigit().weight(.medium))
            }
            .accessibilityElement(children: .combine)

            HStack {
                Text("Inventory confirmed")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(confirmedText ?? "Unconfirmed")
                    .font(.caption.monospacedDigit().weight(.medium))
            }
            .accessibilityElement(children: .combine)
        }
    }
}

public struct VenuePreviewCard: View {
    private let venue: VenueSummary
    private let store: VenueDiscoveryStore
    private let activeGameNames: [String]

    public init(venue: VenueSummary, store: VenueDiscoveryStore, activeGameNames: [String]) {
        self.venue = venue
        self.store = store
        self.activeGameNames = activeGameNames
    }

    public var body: some View {
        let evaluated = CabinetClusterEngine.computeEffectiveCabinetCount(
            venue: venue,
            filter: store.activeFilterOptions
        )
        let badge = CabinetClusterEngine.formatCabinetBadge(
            count: evaluated.effectiveCount,
            inventoryStatus: evaluated.inventoryStatus
        )
        let invDesc = VenueDiscoveryGeometry.describeInventoryStatus(
            status: evaluated.inventoryStatus,
            effectiveCount: evaluated.effectiveCount
        )

        VStack(alignment: .leading, spacing: 10) {
            previewHeader(badge: badge, status: evaluated.inventoryStatus)
            if store.isStaleData {
                StatusPill(label: "Cached venue summary (stale)", tone: .warning)
            }
            statusPillsRow(descriptor: invDesc)
            if !activeGameNames.isEmpty {
                let scope = store.workingOnly ? "working cabinets" : "cabinets"
                Text("Filtered \(scope): \(activeGameNames.joined(separator: ", "))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(RhyviaColor.terracotta)
            }
            if !venue.games.isEmpty {
                gamesStrip
            }
            VenueFreshnessRowsView(
                verifiedAt: venue.verifiedAt,
                inventoryConfirmedAt: venue.lastInventoryConfirmedAt
            )
            Button {
                store.openVenueDetail(slug: venue.slug, forceRefresh: false)
            } label: {
                Text("View cabinets & venue details")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(RhyviaColor.terracotta)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Venue preview: \(venue.name)")
    }

    private func previewHeader(badge: String, status: InventoryStatus) -> some View {
        HStack(alignment: .top, spacing: 12) {
            CabinetCountBadgeView(badgeLabel: badge, inventoryStatus: status)
            VStack(alignment: .leading, spacing: 3) {
                Text(venue.name)
                    .font(.headline)
                    .lineLimit(2)
                let locationParts = [venue.city, venue.countryCode].filter { !$0.isEmpty }
                if !locationParts.isEmpty {
                    Text(locationParts.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !venue.address.isEmpty {
                    Text(venue.address)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 4)
            Button {
                store.dismissPreview()
            } label: {
                Image(systemName: "xmark")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Close venue preview")
        }
    }

    private func statusPillsRow(descriptor: InventoryStatusDescriptor) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                StatusPill(
                    label: descriptor.label,
                    tone: descriptor.isWarning ? .warning : (descriptor.isHealthy ? .healthy : .warning)
                )
                if venue.isVerified {
                    StatusPill(label: "Verified venue", tone: .healthy)
                }
                if store.userLocation != nil, let dist = venue.distanceKm, dist.isFinite {
                    StatusPill(label: "\(VenueDiscoveryGeometry.formatDistanceCompact(dist)) away", tone: .healthy)
                }
                if venue.openReportsCount > 0 {
                    let word = venue.openReportsCount == 1 ? "report" : "reports"
                    StatusPill(label: "\(venue.openReportsCount) open \(word)", tone: .warning)
                }
            }
        }
    }

    private var gamesStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(venue.games.prefix(5)) { game in
                    Text("\(game.shortName) \(game.workingCount)/\(game.cabinetCount)")
                        .font(.caption2.monospacedDigit().weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
    }
}

public struct ClusterPreviewCard: View {
    private let cluster: GroupClusterMarker
    private let store: VenueDiscoveryStore
    private let activeGameNames: [String]

    public init(cluster: GroupClusterMarker, store: VenueDiscoveryStore, activeGameNames: [String]) {
        self.cluster = cluster
        self.store = store
        self.activeGameNames = activeGameNames
    }

    private var allUnknown: Bool {
        cluster.totalCabinets == 0 && cluster.unknownInventoryVenueCount == cluster.venueCount
    }

    private var headingText: String {
        if allUnknown { return "Unconfirmed inventory cluster" }
        let word = cluster.totalCabinets == 1 ? "cabinet" : "cabinets"
        return "\(cluster.totalCabinets) \(word)"
    }

    private var subLineText: String {
        let venueWord = cluster.venueCount == 1 ? "venue" : "venues"
        if cluster.unknownInventoryVenueCount > 0 {
            return "\(cluster.venueCount) \(venueWord) · \(cluster.unknownInventoryVenueCount) unconfirmed"
        }
        return "\(cluster.venueCount) \(venueWord)"
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            clusterHeader
            if store.truncated {
                let totalNote = store.totalInBounds.map { " (\($0) total)" } ?? ""
                StatusPill(label: "More venues exist\(totalNote) — zoom in to load all", tone: .warning)
            }
            clusterMemberList
            clusterFooter
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Cluster preview: \(cluster.summaryLabel)")
    }

    private var clusterHeader: some View {
        HStack(alignment: .top, spacing: 12) {
            CabinetCountBadgeView(
                badgeLabel: cluster.badgeLabel,
                inventoryStatus: allUnknown ? .unknown : .confirmed,
                isCluster: true
            )
            VStack(alignment: .leading, spacing: 4) {
                Text(headingText)
                    .font(.headline)
                Text(subLineText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if cluster.isColocated {
                    StatusPill(label: "Co-located venues", tone: .healthy)
                }
                if !activeGameNames.isEmpty {
                    Text("Game filter: \(activeGameNames.joined(separator: ", "))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(RhyviaColor.terracotta)
                }
            }
            Spacer(minLength: 4)
            Button {
                store.dismissPreview()
            } label: {
                Image(systemName: "xmark")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Close cluster preview")
        }
    }

    private var clusterMemberList: some View {
        let filter = store.activeFilterOptions
        let sorted = store.selectedClusterMembers.sorted { lhs, rhs in
            let leftCount = CabinetClusterEngine.computeEffectiveCabinetCount(
                venue: lhs,
                filter: filter
            ).effectiveCount ?? -1
            let rightCount = CabinetClusterEngine.computeEffectiveCabinetCount(
                venue: rhs,
                filter: filter
            ).effectiveCount ?? -1
            if leftCount != rightCount { return leftCount > rightCount }
            return lhs.name < rhs.name
        }
        return ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(sorted) { member in
                    memberRow(member, filter: filter)
                }
            }
        }
        .frame(maxHeight: 170)
    }

    private func memberRow(_ venue: VenueSummary, filter: ClusterFilterOptions) -> some View {
        let eval = CabinetClusterEngine.computeEffectiveCabinetCount(venue: venue, filter: filter)
        let badge = CabinetClusterEngine.formatCabinetBadge(
            count: eval.effectiveCount,
            inventoryStatus: eval.inventoryStatus
        )
        let desc = VenueDiscoveryGeometry.describeInventoryStatus(
            status: eval.inventoryStatus,
            effectiveCount: eval.effectiveCount
        )
        return Button {
            store.selectVenue(venue, focusCamera: true)
        } label: {
            HStack(spacing: 10) {
                CabinetCountBadgeView(badgeLabel: badge, inventoryStatus: eval.inventoryStatus)
                VStack(alignment: .leading, spacing: 2) {
                    Text(venue.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(desc.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 48)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var clusterFooter: some View {
        if cluster.isColocated {
            Text("These venues share the same location. Select one above to inspect cabinets.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            Button {
                store.zoomIntoCluster(cluster)
            } label: {
                Label("Zoom into cluster", systemImage: "plus.magnifyingglass")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(RhyviaColor.terracotta)
        }
    }
}
