import SwiftUI
import RhyviaAuth
import RhyviaCore
import RhyviaDesignSystem

public struct ProblemReportSheetView: View {
    @Environment(\.dismiss) private var dismiss
    private let store: VenueContributionsStore
    private let session: StoredAuthSession?

    public init(store: VenueContributionsStore, session: StoredAuthSession?) {
        self.store = store
        self.session = session
    }

    public var body: some View {
        NavigationStack {
            Form {
                if let draft = store.problemReportDraft {
                    Section("Issue Details") {
                        Picker("Category", selection: binding(\.category, fallback: draft.category)) {
                            ForEach(ProblemReportCategory.allCases, id: \.self) { category in
                                Text(category.label).tag(category)
                            }
                        }
                        Picker("Severity", selection: binding(\.severity, fallback: draft.severity)) {
                            ForEach(ProblemReportSeverity.allCases, id: \.self) { severity in
                                Text(severity.label).tag(severity)
                            }
                        }
                        TextField("Summary (3-160 chars)", text: binding(\.title, fallback: draft.title))
                        TextField(
                            "Description (5-2000 chars)",
                            text: binding(\.description, fallback: draft.description),
                            axis: .vertical
                        )
                        .lineLimit(3...6)
                    }
                    submissionStatusSection(store.problemReportState)
                }
            }
            .navigationTitle("Report Problem")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Submit") {
                        Task { _ = await store.submitProblemReport(session: session) }
                    }
                    .disabled(isSubmitting(store.problemReportState))
                }
            }
        }
    }

    private func binding<V>(_ keyPath: WritableKeyPath<ProblemReportDraft, V>, fallback: V) -> Binding<V> {
        Binding(
            get: { store.problemReportDraft?[keyPath: keyPath] ?? fallback },
            set: { newValue in store.problemReportDraft?[keyPath: keyPath] = newValue }
        )
    }

    private func isSubmitting<T: Equatable & Sendable>(_ state: SubmissionState<T>) -> Bool {
        if case .submitting = state { return true }
        return false
    }

    @ViewBuilder
    private func submissionStatusSection<T: Equatable & Sendable>(_ state: SubmissionState<T>) -> some View {
        switch state {
        case .idle:
            EmptyView()
        case .submitting:
            Section { ProgressView("Submitting...") }
        case .succeeded(_, let duplicate):
            Section {
                StatusPill(
                    label: duplicate ? "Already submitted." : "Submitted for moderator review.",
                    tone: .healthy
                )
            }
        case .failed(let error):
            Section { StatusPill(label: error.message, tone: .critical) }
        }
    }
}

public struct VenueChangeRequestSheetView: View {
    @Environment(\.dismiss) private var dismiss
    private let store: VenueContributionsStore
    private let session: StoredAuthSession?

    public init(store: VenueContributionsStore, session: StoredAuthSession?) {
        self.store = store
        self.session = session
    }

    public var body: some View {
        NavigationStack {
            Form {
                if let draft = store.venueChangeDraft {
                    Section("Proposed Update") {
                        TextField("Reason for edit (required)", text: reasonBinding(fallback: draft.reason))
                        TextField("Opening hours", text: hoursBinding(fallback: draft.payload.hoursText ?? ""))
                        TextField(
                            "Venue notes",
                            text: notesBinding(fallback: draft.payload.notes ?? ""),
                            axis: .vertical
                        )
                        .lineLimit(2...5)
                    }
                    switch store.venueChangeState {
                    case .idle:
                        EmptyView()
                    case .submitting:
                        Section { ProgressView("Submitting edit...") }
                    case .succeeded(_, let duplicate):
                        Section {
                            StatusPill(
                                label: duplicate ? "Already submitted." : "Edit submitted for review.",
                                tone: .healthy
                            )
                        }
                    case .failed(let error):
                        Section { StatusPill(label: error.message, tone: .critical) }
                    }
                }
            }
            .navigationTitle("Suggest Edit")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Submit") {
                        Task { _ = await store.submitVenueChangeRequest(session: session) }
                    }
                    .disabled(isSubmitting)
                }
            }
        }
    }

    private var isSubmitting: Bool {
        if case .submitting = store.venueChangeState { return true }
        return false
    }

    private func reasonBinding(fallback: String) -> Binding<String> {
        Binding(
            get: { store.venueChangeDraft?.reason ?? fallback },
            set: { store.venueChangeDraft?.reason = $0 }
        )
    }

    private func hoursBinding(fallback: String) -> Binding<String> {
        Binding(
            get: { store.venueChangeDraft?.payload.hoursText ?? fallback },
            set: { store.venueChangeDraft?.payload.hoursText = $0 }
        )
    }

    private func notesBinding(fallback: String) -> Binding<String> {
        Binding(
            get: { store.venueChangeDraft?.payload.notes ?? fallback },
            set: { store.venueChangeDraft?.payload.notes = $0 }
        )
    }
}
