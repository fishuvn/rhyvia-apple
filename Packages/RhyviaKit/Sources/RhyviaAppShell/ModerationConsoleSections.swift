import SwiftUI
import RhyviaCore
import RhyviaDesignSystem
import RhyviaNetworking

extension ModerationConsoleView {
    var venueRequestsList: some View {
        List {
            if store.venueRequests.isEmpty {
                Text("No pending venue change requests.").foregroundStyle(.secondary)
            } else {
                ForEach(store.venueRequests) { item in
                    let busy = store.inFlightItemIDs.contains(item.id)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(item.requestType.label) — \(item.venueName ?? "New Venue")")
                            .font(.headline)
                        Text("By \(item.submitterUsername ?? "Deleted User") · \(item.createdAt)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(item.reason).font(.subheadline)
                        HStack(spacing: 10) {
                            Button("Approve") {
                                Task { await store.approveVenueRequest(session: currentSession(), requestID: item.id) }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(busy)
                            Button("Reject", role: .destructive) {
                                rejectionNote = ""
                                rejectingRequestID = item.id
                            }
                            .buttonStyle(.bordered)
                            .disabled(busy)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    var problemReportsList: some View {
        List {
            if store.problemReports.isEmpty {
                Text("No open or acknowledged problem reports.").foregroundStyle(.secondary)
            } else {
                ForEach(store.problemReports) { item in
                    let busy = store.inFlightItemIDs.contains(item.id)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.title).font(.headline)
                        Text("\(item.venueName ?? item.venueID) · \(item.severity.label) · \(item.status.label)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(item.description).font(.subheadline)
                        HStack(spacing: 10) {
                            if item.status == .open {
                                Button("Acknowledge") {
                                    let update = ProblemReportModerationUpdate(reportID: item.id, status: .acknowledged)
                                    Task { await store.updateProblemReport(session: currentSession(), update: update) }
                                }
                                .buttonStyle(.bordered)
                                .disabled(busy)
                            }
                            Button("Resolve / Dismiss") {
                                reportTargetStatus = .resolved
                                reportResolutionNote = ""
                                autoRestoreCabinet = item.cabinetID != nil
                                reviewingReport = item
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(busy)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    var abuseFlagsList: some View {
        List {
            if store.contentFlags.isEmpty {
                Text("No open abuse reports.").foregroundStyle(.secondary)
            } else {
                ForEach(store.contentFlags) { flag in
                    let busy = store.inFlightItemIDs.contains(flag.id)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(flag.targetType.label) · \(flag.targetID.prefix(8))").font(.headline)
                        Text("Reported by \(flag.reporterUsername ?? "Deleted User") · \(flag.createdAt)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(flag.reason).font(.subheadline)
                        HStack(spacing: 8) {
                            Button("Resolve & Hide", role: .destructive) { confirmingHideFlag = flag }
                                .buttonStyle(.borderedProminent)
                                .disabled(busy)
                            Button("Resolve") {
                                Task {
                                    await store.resolveContentFlag(
                                        session: currentSession(),
                                        flagID: flag.id,
                                        status: .resolved,
                                        hideTarget: false
                                    )
                                }
                            }
                            .buttonStyle(.bordered)
                            .disabled(busy)
                            Button("Dismiss") {
                                Task {
                                    await store.resolveContentFlag(
                                        session: currentSession(),
                                        flagID: flag.id,
                                        status: .dismissed,
                                        hideTarget: false
                                    )
                                }
                            }
                            .buttonStyle(.bordered)
                            .disabled(busy)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    var auditHistoryList: some View {
        List {
            Section {
                Text(
                    "Read-only audit log from verified server tables (venue revisions and resolved abuse flags). "
                        + "Standalone forum pin/lock/hide toggles are not yet logged in a separate table."
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            if store.auditEntries.isEmpty {
                Text("No audit history recorded yet.").foregroundStyle(.secondary)
            } else {
                ForEach(store.auditEntries) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(entry.source.rawValue): \(entry.actionLabel)").font(.headline)
                        Text(entry.summary).font(.subheadline)
                        Text("\(entry.actorLabel) · \(entry.occurredAt)").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    func problemReportReviewSheet(_ item: ModerationProblemReportItem) -> some View {
        NavigationStack {
            Form {
                Picker("Decision", selection: $reportTargetStatus) {
                    Text("Resolved").tag(ProblemReportStatus.resolved)
                    Text("Dismissed").tag(ProblemReportStatus.dismissed)
                }
                TextField("Resolution note (optional)", text: $reportResolutionNote, axis: .vertical)
                if item.cabinetID != nil && reportTargetStatus == .resolved {
                    Toggle("Auto-restore cabinet if no other open reports remain", isOn: $autoRestoreCabinet)
                }
            }
            .navigationTitle("Review Report")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { reviewingReport = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Confirm") {
                        let update = ProblemReportModerationUpdate(
                            reportID: item.id,
                            status: reportTargetStatus,
                            resolutionNote: reportResolutionNote,
                            autoRestoreCabinet: autoRestoreCabinet
                        )
                        Task { await store.updateProblemReport(session: currentSession(), update: update) }
                        reviewingReport = nil
                    }
                }
            }
        }
    }

    var rejectAlertBinding: Binding<Bool> {
        Binding(get: { rejectingRequestID != nil }, set: { if !$0 { rejectingRequestID = nil } })
    }

    var hideFlagAlertBinding: Binding<Bool> {
        Binding(get: { confirmingHideFlag != nil }, set: { if !$0 { confirmingHideFlag = nil } })
    }

    var staleConflictAlertBinding: Binding<Bool> {
        Binding(
            get: {
                if case .staleRevisionConflict = store.actionState { return true }
                return false
            },
            set: { if !$0 { store.clearActionBanner() } }
        )
    }
}
