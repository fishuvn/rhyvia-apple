import SwiftUI
import RhyviaAuth
import RhyviaCore
import RhyviaDesignSystem
import RhyviaNetworking

public struct ModerationConsoleView: View {
    @Bindable var store: ModerationStore
    let currentSession: () -> StoredAuthSession?
    @State var rejectingRequestID: String?
    @State var rejectionNote = ""
    @State var confirmingHideFlag: ModerationContentFlagItem?
    @State var reviewingReport: ModerationProblemReportItem?
    @State var reportTargetStatus: ProblemReportStatus = .resolved
    @State var reportResolutionNote = ""
    @State var autoRestoreCabinet = true

    public init(store: ModerationStore, currentSession: @escaping () -> StoredAuthSession?) {
        self.store = store
        self.currentSession = currentSession
    }

    public var body: some View {
        VStack(spacing: 10) {
            banners
            if !store.accountSafety.canAccessModeration {
                permissionDeniedView
            } else {
                Picker("Queue", selection: $store.activeTab) {
                    ForEach(ModerationQueueTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                if store.isLoadingQueues {
                    ProgressView("Loading moderation queues...")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let err = store.queueError {
                    VStack(spacing: 10) {
                        StatusPill(label: err.message, tone: .critical)
                        Button("Retry") {
                            Task { await store.loadQueues(session: currentSession()) }
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding()
                } else {
                    activeQueueContent
                }
            }
        }
        .task { await store.loadQueues(session: currentSession()) }
        .alert("Reject Venue Request", isPresented: rejectAlertBinding) {
            TextField("Rejection reason (min 3 chars)", text: $rejectionNote)
            Button("Confirm Reject", role: .destructive) {
                if let reqID = rejectingRequestID {
                    Task {
                        await store.rejectVenueRequest(
                            session: currentSession(),
                            requestID: reqID,
                            reviewNote: rejectionNote
                        )
                    }
                }
                rejectingRequestID = nil
            }
            Button("Cancel", role: .cancel) { rejectingRequestID = nil }
        }
        .alert("Hide Flagged Content?", isPresented: hideFlagAlertBinding) {
            Button("Hide & Resolve", role: .destructive) {
                if let flag = confirmingHideFlag {
                    Task {
                        await store.resolveContentFlag(
                            session: currentSession(),
                            flagID: flag.id,
                            status: .resolved,
                            hideTarget: true
                        )
                    }
                }
                confirmingHideFlag = nil
            }
            Button("Cancel", role: .cancel) { confirmingHideFlag = nil }
        } message: {
            Text("Marks the abuse report resolved and hides the target from public views.")
        }
        .alert("Venue Modified Since Submission", isPresented: staleConflictAlertBinding) {
            Button("Force Apply", role: .destructive) {
                if case .staleRevisionConflict(let reqID, let note, let markVerified, _) = store.actionState {
                    Task {
                        await store.approveVenueRequest(
                            session: currentSession(),
                            requestID: reqID,
                            reviewNote: note,
                            markVerified: markVerified,
                            forceApply: true
                        )
                    }
                }
            }
            Button("Cancel", role: .cancel) { store.clearActionBanner() }
        } message: {
            if case .staleRevisionConflict(_, _, _, let msg) = store.actionState {
                Text(msg)
            }
        }
        .sheet(item: $reviewingReport) { item in
            problemReportReviewSheet(item)
        }
    }

    @ViewBuilder
    private var banners: some View {
        if let restriction = store.accountSafety.restrictionBanner {
            StatusPill(label: restriction, tone: .critical).padding(.horizontal, 16)
        }
        if let revoked = store.permissionRevokedBanner {
            StatusPill(label: revoked, tone: .warning).padding(.horizontal, 16)
        }
        if case .succeeded(let msg) = store.actionState {
            StatusPill(label: msg, tone: .healthy).padding(.horizontal, 16)
        } else if case .failed(let err) = store.actionState {
            StatusPill(label: err.message, tone: .critical).padding(.horizontal, 16)
        }
    }

    private var permissionDeniedView: some View {
        VStack(spacing: 12) {
            Text(store.accountSafety.isBanned ? "Account Suspended (Read-Only)" : "Moderator Access Required")
                .font(.headline)
            Text(
                store.accountSafety.isBanned
                    ? "Suspended accounts cannot access moderation tools or submit community changes."
                    : "Only verified active moderators and admins can review queues and audit history."
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            if !store.accountSafety.isBanned {
                Button("Recheck Permissions") {
                    Task { await store.loadQueues(session: currentSession()) }
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(24)
    }

    @ViewBuilder
    private var activeQueueContent: some View {
        switch store.activeTab {
        case .venueRequests:
            venueRequestsList
        case .problemReports:
            problemReportsList
        case .abuseFlags:
            abuseFlagsList
        case .auditHistory:
            auditHistoryList
        }
    }
}
