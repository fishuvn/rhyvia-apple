import SwiftUI
import RhyviaAuth
import RhyviaCore
import RhyviaDesignSystem
import RhyviaNetworking

public struct ProfileManagementView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Bindable private var store: ProfileAndAccountStore
    @State private var showDeleteConfirmation = false
    @State private var deleteInput = ""
    private let avatarUploadStore: MediaUploadStore?
    private let isAuthConfigured: Bool
    private let isSigningIn: Bool
    private let onStartOAuthSignIn: ((OAuthProvider) -> Void)?
    private let currentSession: () -> StoredAuthSession?
    private let resolveSession: (@MainActor () async -> StoredAuthSession?)?

    public init(
        store: ProfileAndAccountStore,
        avatarUploadStore: MediaUploadStore? = nil,
        isAuthConfigured: Bool = false,
        isSigningIn: Bool = false,
        onStartOAuthSignIn: ((OAuthProvider) -> Void)? = nil,
        currentSession: @escaping () -> StoredAuthSession? = { nil },
        resolveSession: (@MainActor () async -> StoredAuthSession?)? = nil
    ) {
        self.store = store
        self.avatarUploadStore = avatarUploadStore
        self.isAuthConfigured = isAuthConfigured
        self.isSigningIn = isSigningIn
        self.onStartOAuthSignIn = onStartOAuthSignIn
        self.currentSession = currentSession
        self.resolveSession = resolveSession
    }

    public var body: some View {
        Form {
            if let stale = store.staleBanner {
                Section { StatusPill(label: stale, tone: .warning) }
            }
            actionStatusSection
            avatarSection
            profileEditorSections
            accountLifecycleSection
        }
        .sheet(isPresented: $showDeleteConfirmation) {
            deleteConfirmationSheet
        }
        .task(id: currentSession()?.userID ?? "guest") {
            if let session = await resolvedSession(),
               store.profile == nil || store.activeUserID != session.userID {
                await store.loadProfile(session: session)
            }
        }
    }

    @ViewBuilder
    private var avatarSection: some View {
        if let profile = store.profile {
            Section("Profile Avatar") {
                avatarHeader(profile)
                if let avatarUploadStore {
                    MediaPhotoUploadControl(
                        store: avatarUploadStore,
                        purpose: .avatar,
                        entityID: profile.id,
                        isDisabled: profile.isBanned,
                        currentSession: currentSession
                    ) { _ in
                        Task { await store.loadProfile(session: currentSession()) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func avatarHeader(_ profile: UserProfile) -> some View {
        let avatar = MediaAvatarImageView(
            fallbackURL: profile.avatarURL,
            displayName: profile.displayName ?? profile.username,
            size: 64
        )
        let summary = VStack(alignment: .leading, spacing: 2) {
            Text(profile.displayName?.isEmpty == false ? (profile.displayName ?? profile.username) : profile.username)
                .font(.headline)
            Text("@\(profile.username)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                avatar
                summary
            }
        } else {
            HStack(spacing: 12) {
                avatar
                summary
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
                    Task { await store.loadProfile(session: await resolvedSession()) }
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
                    Task { _ = await store.saveProfile(session: await resolvedSession()) }
                }
                .disabled(store.saveState == .saving || store.profile?.isBanned == true)
            }
        } else {
            GuestSignInSection(
                isAuthConfigured: isAuthConfigured,
                isSigningIn: isSigningIn,
                onStartOAuthSignIn: onStartOAuthSignIn
            )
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
                        Task { _ = await store.deleteAccount(session: await resolvedSession(), confirmationText: text) }
                    }
                    .disabled(!AccountDeletionContract.isConfirmationValid(deleteInput))
                }
            }
        }
    }
}

private extension ProfileManagementView {
    func resolvedSession() async -> StoredAuthSession? {
        if let resolveSession { return await resolveSession() }
        return currentSession()
    }
}

struct GuestSignInSection: View {
    @Environment(\.colorScheme) private var scheme
    let isAuthConfigured: Bool
    let isSigningIn: Bool
    let onStartOAuthSignIn: ((OAuthProvider) -> Void)?

    var body: some View {
        Section {
            ArcadeBanner(
                scene: .profile, title: "RHYVIA", detail: "Your player profile", actionable: false
            )
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
        Section("Sign In") {
            Text("Join discussions, report cabinet updates and see replies in your inbox.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if isAuthConfigured, let onStartOAuthSignIn {
                VStack(spacing: 12) {
                    providerButton(.discord, symbol: "bubble.left.and.bubble.right.fill", action: onStartOAuthSignIn)
                    providerButton(.google, symbol: "person.crop.circle.fill", action: onStartOAuthSignIn)
                    if isSigningIn {
                        ProgressView("Waiting for sign-in…").font(.subheadline)
                    }
                }
                .padding(.vertical, 6)
                .disabled(isSigningIn)
            } else {
                StatusPill(label: "Sign-in is not configured in this build.", tone: .warning)
            }
        }
    }

    private func providerButton(
        _ provider: OAuthProvider,
        symbol: String,
        action: @escaping (OAuthProvider) -> Void
    ) -> some View {
        Button { action(provider) } label: {
            Label(provider.label, systemImage: symbol)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 32)
                .padding(.vertical, 2)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .tint(provider == .discord ? Color(red: 0.29, green: 0.32, blue: 0.84) : Color.primary)
        .foregroundStyle(provider == .discord ? Color.white : (scheme == .dark ? Color.black : Color.white))
    }
}
