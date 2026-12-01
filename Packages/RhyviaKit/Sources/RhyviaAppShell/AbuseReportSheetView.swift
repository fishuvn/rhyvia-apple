import SwiftUI
import RhyviaAuth
import RhyviaCore
import RhyviaDesignSystem

public struct AbuseReportSheetView: View {
    @Bindable var store: ModerationStore
    let currentSession: () -> StoredAuthSession?

    public init(store: ModerationStore, currentSession: @escaping () -> StoredAuthSession?) {
        self.store = store
        self.currentSession = currentSession
    }

    public var body: some View {
        NavigationStack {
            Form {
                if let draft = store.abuseReportDraft {
                    Section {
                        Text(
                            "Reports are reviewed privately by moderators. "
                                + "Your identity is never shown to the reported author."
                        )
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                    Section("Reason") {
                        Picker(
                            "Category",
                            selection: Binding(
                                get: { draft.reasonCategory },
                                set: { store.abuseReportDraft?.reasonCategory = $0 }
                            )
                        ) {
                            ForEach(AbuseReportReasonCategory.allCases) { category in
                                Text(category.label).tag(category)
                            }
                        }
                        TextField(
                            "Additional details (optional unless Other)",
                            text: Binding(
                                get: { draft.detail },
                                set: { store.abuseReportDraft?.detail = $0 }
                            ),
                            axis: .vertical
                        )
                        .lineLimit(3...6)
                    }
                    statusSection
                }
            }
            .navigationTitle("Report \(store.abuseReportDraft?.targetType.label ?? "Content")")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isSubmitted ? "Done" : "Cancel") { store.dismissAbuseReport() }
                }
                if !isSubmitted {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(isSubmitting ? "Submitting..." : "Confirm") {
                            Task { await store.submitAbuseReport(session: currentSession()) }
                        }
                        .disabled(isSubmitting || store.abuseReportDraft?.validate() != nil)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var statusSection: some View {
        switch store.abuseReportState {
        case .failed(let err):
            Section { StatusPill(label: err.message, tone: .critical) }
        case .submitted(_, let msg):
            Section { StatusPill(label: msg, tone: .healthy) }
        default:
            EmptyView()
        }
    }

    private var isSubmitting: Bool {
        if case .submitting = store.abuseReportState { return true }
        return false
    }

    private var isSubmitted: Bool {
        if case .submitted = store.abuseReportState { return true }
        return false
    }
}
