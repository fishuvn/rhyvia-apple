import SwiftUI
import RhyviaAuth
import RhyviaCore
import RhyviaDesignSystem

public struct VenueDetailSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showReportSheet = false
    @State private var showEditSheet = false
    private let presentation: VenueDetailPresentation
    private let store: VenueDiscoveryStore
    private let contributionsStore: VenueContributionsStore?
    private let mediaUploadStore: MediaUploadStore?
    private let session: StoredAuthSession?

    public init(
        presentation: VenueDetailPresentation,
        store: VenueDiscoveryStore,
        contributionsStore: VenueContributionsStore? = nil,
        mediaUploadStore: MediaUploadStore? = nil,
        session: StoredAuthSession? = nil
    ) {
        self.presentation = presentation
        self.store = store
        self.contributionsStore = contributionsStore
        self.mediaUploadStore = mediaUploadStore
        self.session = session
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
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: presentation.id)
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
                if !detail.photos.isEmpty || mediaUploadStore != nil {
                    VenuePhotoStripView(photos: detail.photos)
                }
                if let mediaUploadStore {
                    MediaPhotoUploadControl(
                        store: mediaUploadStore,
                        purpose: .venuePhoto,
                        entityID: venue.id,
                        defaultPhotoType: "cabinet",
                        currentSession: { session },
                        onUploadCompleted: { _ in
                            store.openVenueDetail(slug: venue.slug, forceRefresh: true)
                        }
                    )
                }
                if let contributionsStore {
                    contributionActionsRow(venueID: venue.id, store: contributionsStore)
                }
                metadataSection(venue: venue)
                cabinetsSection(cabinets: detail.cabinets)
            }
            .padding(16)
        }
        .sheet(isPresented: $showReportSheet) {
            if let contributionsStore {
                ProblemReportSheetView(store: contributionsStore, session: session)
            }
        }
        .sheet(isPresented: $showEditSheet) {
            if let contributionsStore {
                VenueChangeRequestSheetView(store: contributionsStore, session: session)
            }
        }
    }

    @ViewBuilder
    private func contributionActionsRow(venueID: String, store: VenueContributionsStore) -> some View {
        let reportButton = Button("Report issue") {
            store.startProblemReportDraft(venueID: venueID, cabinetID: nil)
            showReportSheet = true
        }
        .buttonStyle(.bordered)
        .frame(maxWidth: .infinity, minHeight: 44)

        let editButton = Button("Suggest edit") {
            store.startVenueChangeDraft(
                VenueChangeRequestDraft(requestType: .updateVenue, venueID: venueID)
            )
            showEditSheet = true
        }
        .buttonStyle(.bordered)
        .frame(maxWidth: .infinity, minHeight: 44)

        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 8) {
                reportButton
                editButton
            }
        } else {
            HStack(spacing: 8) {
                reportButton
                editButton
            }
        }
    }

    @ViewBuilder
    private func headerBlock(venue: PublicVenueDetail, badge: String) -> some View {
        let badgeView = CabinetCountBadgeView(badgeLabel: badge, inventoryStatus: venue.inventoryStatus)
        let details = venueHeaderDetails(venue: venue)
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                badgeView
                details
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                badgeView
                details
            }
        }
    }

    private func venueHeaderDetails(venue: PublicVenueDetail) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(venue.name)
                .font(.title3.bold())
            Text("\(venue.address), \(venue.city), \(venue.countryCode)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            headerStatusPills(venue: venue)
        }
    }

    @ViewBuilder
    private func headerStatusPills(venue: PublicVenueDetail) -> some View {
        let workingText = "\(venue.workingCabinetCount)/\(venue.totalCabinetCount) working"
        let workingPill = StatusPill(
            label: workingText,
            tone: venue.workingCabinetCount == venue.totalCabinetCount ? .healthy : .warning
        )
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
                workingPill
                if venue.openHighSeverityReportsCount > 0 {
                    StatusPill(
                        label: "\(venue.openHighSeverityReportsCount) high-severity issue(s)",
                        tone: .critical
                    )
                }
            }
        } else {
            HStack(spacing: 6) {
                workingPill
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

private extension VenueDetailSheetView {
    @ViewBuilder
    func metadataSection(venue: PublicVenueDetail) -> some View {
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

    func cabinetsSection(cabinets: [PublicVenueCabinet]) -> some View {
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

    func cabinetRow(_ cabinet: PublicVenueCabinet) -> some View {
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
            if let contributionsStore {
                let confirmState = contributionsStore.cabinetConfirmStates[cabinet.id] ?? .idle
                cabinetConfirmView(cabinetID: cabinet.id, state: confirmState, store: contributionsStore)
            }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    func cabinetConfirmView(
        cabinetID: String,
        state: CabinetConfirmState,
        store: VenueContributionsStore
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            let isSubmitting: Bool = {
                if case .submitting = state { return true }
                return false
            }()
            let buttonLabel: String = {
                switch state {
                case .idle: "Confirm working"
                case .submitting: "Confirming..."
                case .confirmed: "Confirmed working"
                case .failed(let err): err.retryable ? "Retry confirmation" : "Confirm working"
                }
            }()
            Button(buttonLabel) {
                Task { _ = await store.confirmCabinetWorking(session: session, cabinetID: cabinetID) }
            }
            .buttonStyle(.bordered)
            .disabled(isSubmitting)
            .frame(maxWidth: .infinity, minHeight: 44)
            if case .confirmed(let confirmedAt) = state {
                StatusPill(label: "Confirmed at \(confirmedAt)", tone: .healthy)
            } else if case .failed(let error) = state {
                StatusPill(label: error.message, tone: .warning)
            }
        }
    }
}
