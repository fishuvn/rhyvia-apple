import SwiftUI
import RhyviaCore
import RhyviaDesignSystem

public struct VenueDetailSheetView: View {
    @Environment(\.dismiss) private var dismiss
    private let presentation: VenueDetailPresentation
    private let store: VenueDiscoveryStore

    public init(presentation: VenueDetailPresentation, store: VenueDiscoveryStore) {
        self.presentation = presentation
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            Group {
                switch presentation.phase {
                case .loading:
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Loading venue cabinets & details...")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .error(let error):
                    errorView(error)
                case .loaded(let detail, let isStale, let notice):
                    loadedScrollContent(detail: detail, isStale: isStale, notice: notice)
                }
            }
            .navigationTitle(navigationTitleText)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        store.closeVenueDetail()
                        dismiss()
                    }
                }
            }
        }
    }

    private var navigationTitleText: String {
        if case .loaded(let detail, _, _) = presentation.phase {
            return detail.venue.name
        }
        return "Venue Details"
    }

    private func errorView(_ error: AppError) -> some View {
        VStack(spacing: 14) {
            StatusPill(label: error.message, tone: .critical)
            Button("Retry") {
                store.openVenueDetail(slug: presentation.slug, forceRefresh: true)
            }
            .buttonStyle(.borderedProminent)
            .frame(minHeight: 44)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func loadedScrollContent(
        detail: PublicVenueDetailResponse,
        isStale: Bool,
        notice: String?
    ) -> some View {
        let venue = detail.venue
        let badge = CabinetClusterEngine.formatCabinetBadge(
            count: venue.inventoryStatus == .unknown ? nil : venue.totalCabinetCount,
            inventoryStatus: venue.inventoryStatus
        )
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if isStale, let notice {
                    StatusPill(label: notice, tone: .warning)
                }
                headerBlock(venue: venue, badge: badge)
                VenueFreshnessRowsView(
                    verifiedAt: venue.verifiedAt,
                    inventoryConfirmedAt: venue.lastInventoryConfirmedAt
                )
                metadataSection(venue: venue)
                cabinetsSection(cabinets: detail.cabinets)
            }
            .padding(16)
        }
    }

    private func headerBlock(venue: PublicVenueDetail, badge: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            CabinetCountBadgeView(badgeLabel: badge, inventoryStatus: venue.inventoryStatus)
            VStack(alignment: .leading, spacing: 4) {
                Text(venue.name)
                    .font(.title3.bold())
                Text("\(venue.address), \(venue.city), \(venue.countryCode)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    let workingText = "\(venue.workingCabinetCount)/\(venue.totalCabinetCount) working"
                    StatusPill(
                        label: workingText,
                        tone: venue.workingCabinetCount == venue.totalCabinetCount ? .healthy : .warning
                    )
                    if venue.openHighSeverityReportsCount > 0 {
                        StatusPill(
                            label: "\(venue.openHighSeverityReportsCount) high-severity issue(s)",
                            tone: .critical
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func metadataSection(venue: PublicVenueDetail) -> some View {
        if let hours = venue.hoursText, !hours.isEmpty {
            Label(hours, systemImage: "clock")
                .font(.subheadline)
        }
        if let notes = venue.notes, !notes.isEmpty {
            Text(notes)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        if let rawURL = venue.websiteURL,
           let parsedURL = URL(string: rawURL),
           ["https", "http"].contains(parsedURL.scheme?.lowercased() ?? "") {
            Link(destination: parsedURL) {
                Label("Venue website", systemImage: "safari")
                    .font(.subheadline.weight(.medium))
            }
            .frame(minHeight: 44, alignment: .leading)
        }
    }

    private func cabinetsSection(cabinets: [PublicVenueCabinet]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Cabinets (\(cabinets.count))")
                .font(.headline)
            if cabinets.isEmpty {
                Text("No verified cabinet rows reported yet for this venue.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(cabinets) { cabinet in
                    cabinetRow(cabinet)
                }
            }
        }
    }

    private func cabinetRow(_ cabinet: PublicVenueCabinet) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(cabinet.label)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                StatusPill(
                    label: cabinet.isWorking ? "Working" : "Issue reported",
                    tone: cabinet.isWorking ? .healthy : .warning
                )
            }
            let priceText: String? = cabinet.priceAmount.map { amount in
                let currency = cabinet.priceCurrency ?? ""
                return "\(Int(amount)) \(currency)".trimmingCharacters(in: .whitespaces)
            }
            let details = [
                cabinet.game?.shortName,
                cabinet.versionEdition,
                "Payment: \(cabinet.paymentType.rawValue)",
                priceText,
            ].compactMap { $0 }
            Text(details.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
            if let note = cabinet.conditionNote, !note.isEmpty {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}
