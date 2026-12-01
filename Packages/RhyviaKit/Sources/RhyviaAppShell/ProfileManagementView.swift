import SwiftUI
import RhyviaAuth
import RhyviaCore
import RhyviaDesignSystem

public struct ProfileManagementView: View {
    @Bindable private var store: ProfileAndAccountStore
    @State private var showDeleteConfirmation = false
    @State private var deleteInput = ""
    private let currentSession: () -> StoredAuthSession?

    public init(
        store: ProfileAndAccountStore,
        currentSession: @escaping () -> StoredAuthSession? = { nil }
    ) {
        self.store = store
        self.currentSession = currentSession
    }

    public var body: some View {
        Form {
            if let stale = store.staleBanner {
                Section { StatusPill(label: stale, tone: .warning) }
            }
            actionStatusSection
            profileEditorSections
            accountLifecycleSection
        }
        .sheet(isPresented: $showDeleteConfirmation) {
            deleteConfirmationSheet
        }
        .task {
            if let session = currentSession(), store.profile == nil {
                await store.loadProfile(session: session)
            }
        }
    }

    @ViewBuilder
    private var actionStatusSection: some View {
        switch store.accountActionState {
        case .signedOut:
            Section { StatusPill(label: "Signed out and local account data cleared", tone: .healthy) }
        case .deleted:
            Section { StatusPill(label: "Account permanently deleted and local data cleared", tone: .healthy) }
        case .failed(let err):
            Section { StatusPill(label: err.message, tone: .critical) }
        case .idle, .working:
            EmptyView()
        }
    }

    @ViewBuilder
    private var profileEditorSections: some View {
        if store.isLoading && store.profile == nil {
            Section { ProgressView("Loading profile...") }
        } else if let err = store.loadError, store.profile == nil {
            Section {
                StatusPill(label: err.message, tone: .warning)
                Button("Retry") {
                    Task { await store.loadProfile(session: currentSession()) }
                }
            }
        } else if let draft = store.draft {
            Section("Profile Details") {
                if let profile = store.profile {
                    Text("Role: \(profile.role) (server-managed)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                TextField(
                    "Username (3-32 chars)",
                    text: Binding(get: { draft.username }, set: { store.draft?.username = $0 })
                )
                TextField(
                    "Display Name (max 64)",
                    text: Binding(get: { draft.displayName }, set: { store.draft?.displayName = $0 })
                )
                TextField(
                    "Bio (max 500)",
                    text: Binding(get: { draft.bio }, set: { store.draft?.bio = $0 }),
                    axis: .vertical
                )
                .lineLimit(2...4)
                TextField(
                    "Home Country (2-letter ISO, e.g. JP)",
                    text: Binding(
                        get: { draft.homeCountry },
                        set: { store.draft?.homeCountry = String($0.uppercased().prefix(2)) }
                    )
                )
                if store.profile?.isBanned == true {
                    StatusPill(
                        label: "Account suspended — profile editing is disabled (read-only mode).",
                        tone: .critical
                    )
                }
                if case .saved = store.saveState {
                    StatusPill(label: "Profile saved", tone: .healthy)
                } else if case .failed(let err) = store.saveState {
                    StatusPill(label: err.message, tone: .critical)
                }
                Button(store.saveState == .saving ? "Saving..." : "Save Profile") {
                    Task { _ = await store.saveProfile(session: currentSession()) }
                }
                .disabled(store.saveState == .saving || store.profile?.isBanned == true)
            }
        } else {
            Section {
                Text("Sign in to edit your profile, manage sessions, or request account deletion.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var accountLifecycleSection: some View {
        if store.draft != nil {
            Section("Account & Session") {
                Button("Sign Out") {
                    Task { await store.signOut(session: currentSession()) }
                }
                .disabled(store.accountActionState == .working)
            }
            Section("Danger Zone") {
                Text(
                    "Deleting your account permanently removes your profile, push tokens, and uploaded media. " +
                        "Public forum posts remain attributed to Deleted User."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                Button("Delete Account", role: .destructive) {
                    deleteInput = ""
                    showDeleteConfirmation = true
                }
                .disabled(store.accountActionState == .working)
            }
        }
    }

    private var deleteConfirmationSheet: some View {
        NavigationStack {
            Form {
                Section("Permanent Account Deletion") {
                    Text(
                        "This cannot be undone. Type DELETE below to permanently delete your RHYVIA account " +
                            "and clear all local session data."
                    )
                    .font(.subheadline)
                    TextField("Type DELETE", text: $deleteInput)
                }
            }
            .navigationTitle("Confirm Deletion")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showDeleteConfirmation = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Confirm Delete", role: .destructive) {
                        let text = deleteInput
                        showDeleteConfirmation = false
                        Task { _ = await store.deleteAccount(session: currentSession(), confirmationText: text) }
                    }
                    .disabled(!AccountDeletionContract.isConfirmationValid(deleteInput))
                }
            }
        }
    }
}
