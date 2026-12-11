import SwiftUI
import RhyviaAuth
import RhyviaCore
import RhyviaDesignSystem
import RhyviaNetworking

public enum ProfileHubSection: String, CaseIterable, Identifiable, Hashable, Sendable {
    case inbox = "Inbox"
    case account = "Profile"
    case preferences = "Preferences"
    case contributions = "Contributions"
    case moderation = "Moderation"
    case about = "About"

    public var id: String { rawValue }
}

public struct ProfileHubView: View {
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    @State private var activeSection: ProfileHubSection?
    @State var pushSnapshot: PushLifecycleSnapshot = PushLifecycleSnapshot()
    let notificationsStore: NotificationsStore
    let contributionsStore: VenueContributionsStore
    private let profileStore: ProfileAndAccountStore?
    private let moderationStore: ModerationStore?
    private let avatarUploadStore: MediaUploadStore?
    let pushActor: PushTokenLifecycleActor?
    private let environment: RhyviaEnvironment?
    private let appVersion: String
    private let requestedSection: Binding<ProfileHubSection?>
    private let authErrorMessage: String?
    private let onDismissAuthError: (() -> Void)?
    private let isSigningIn: Bool
    private let onStartOAuthSignIn: ((OAuthProvider) -> Void)?
    let currentSession: () -> StoredAuthSession?
    private let resolveSession: (@MainActor () async -> StoredAuthSession?)?
    let onOpenDeepLink: (RhyviaDeepLink) -> Void

    public init(
        notificationsStore: NotificationsStore,
        contributionsStore: VenueContributionsStore,
        profileStore: ProfileAndAccountStore? = nil,
        moderationStore: ModerationStore? = nil,
        avatarUploadStore: MediaUploadStore? = nil,
        pushActor: PushTokenLifecycleActor? = nil,
        environment: RhyviaEnvironment? = nil,
        appVersion: String = RhyviaAppVersion.fallbackMarketingVersion,
        requestedSection: Binding<ProfileHubSection?> = .constant(nil),
        authErrorMessage: String? = nil,
        onDismissAuthError: (() -> Void)? = nil,
        isSigningIn: Bool = false,
        onStartOAuthSignIn: ((OAuthProvider) -> Void)? = nil,
        currentSession: @escaping () -> StoredAuthSession? = { nil },
        resolveSession: (@MainActor () async -> StoredAuthSession?)? = nil,
        onOpenDeepLink: @escaping (RhyviaDeepLink) -> Void = { _ in }
    ) {
        self.notificationsStore = notificationsStore
        self.contributionsStore = contributionsStore
        self.profileStore = profileStore
        self.moderationStore = moderationStore
        self.avatarUploadStore = avatarUploadStore
        self.pushActor = pushActor
        self.environment = environment
        self.appVersion = appVersion
        self.requestedSection = requestedSection
        self.authErrorMessage = authErrorMessage
        self.onDismissAuthError = onDismissAuthError
        self.isSigningIn = isSigningIn
        self.onStartOAuthSignIn = onStartOAuthSignIn
        self.currentSession = currentSession
        self.resolveSession = resolveSession
        self.onOpenDeepLink = onOpenDeepLink
    }

    public var body: some View {
        Group {
            if currentSession() == nil {
                guestProfileView
            } else {
                signedInProfileHubView
            }
        }
        .navigationTitle("Profile")
        .navigationDestination(item: $activeSection) { section in
            sectionDestination(for: section)
                .navigationTitle(section.rawValue)
        }
        .onChange(of: requestedSection.wrappedValue) { _, newValue in
            applyRequestedSection(newValue)
        }
        .task(id: currentSession()?.userID ?? "guest") {
            if currentSession() == nil && activeSection != .about {
                activeSection = nil
            }
            applyRequestedSection(requestedSection.wrappedValue)
            if let pushActor {
                pushSnapshot = await pushActor.refreshPermissionStatus()
            }
            if let session = await resolvedSession() {
                await notificationsStore.loadInitial(session: session)
                await notificationsStore.loadPreferences(session: session)
                _ = await moderationStore?.refreshAuthority(session: session)
            }
        }
    }

    private var guestProfileView: some View {
        Form {
            if let authErrorMessage, !authErrorMessage.isEmpty {
                Section { authErrorBanner(authErrorMessage) }
            }
            guestAccountActionSection
            GuestSignInSection(
                isAuthConfigured: environment?.isSupabaseConfigured == true,
                isSigningIn: isSigningIn,
                onStartOAuthSignIn: onStartOAuthSignIn
            )
            if environment != nil {
                Section("App") {
                    profileHubRow(
                        title: "About",
                        subtitle: "App version, privacy policy, and licenses",
                        systemImage: "info.circle"
                    ) {
                        activeSection = .about
                    }
                }
            }
        }
    }

    private var signedInProfileHubView: some View {
        List {
            if let authErrorMessage, !authErrorMessage.isEmpty {
                Section { authErrorBanner(authErrorMessage) }
            }
            if let banner = moderationStore?.accountSafety.restrictionBanner {
                Section { StatusPill(label: banner, tone: .critical) }
            }
            Section {
                Button { activeSection = .account } label: {
                    ArcadeBanner(scene: .profile, title: accountRowTitle, detail: accountRowSubtitle)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            Section("Activity & Settings") {
                profileHubRow(
                    title: "Inbox",
                    subtitle: "Replies, mentions, and moderation updates",
                    systemImage: "bell",
                    badgeText: notificationsStore.unreadCount > 0 ? "\(notificationsStore.unreadCount)" : nil
                ) {
                    activeSection = .inbox
                }
                profileHubRow(
                    title: "Preferences",
                    subtitle: "Push notifications and alert categories",
                    systemImage: "slider.horizontal.3"
                ) {
                    activeSection = .preferences
                }
                profileHubRow(
                    title: "Contributions",
                    subtitle: "Problem reports and venue change requests",
                    systemImage: "clock.arrow.circlepath"
                ) {
                    activeSection = .contributions
                }
                if moderationStore?.accountSafety.canAccessModeration == true {
                    profileHubRow(
                        title: "Moderation",
                        subtitle: "Review queues and content flags",
                        systemImage: "shield"
                    ) {
                        activeSection = .moderation
                    }
                }
            }
            if environment != nil {
                Section("App") {
                    profileHubRow(
                        title: "About",
                        subtitle: "App version, privacy policy, and licenses",
                        systemImage: "info.circle"
                    ) {
                        activeSection = .about
                    }
                }
            }
        }
    }
}

private extension ProfileHubView {
    var accountRowTitle: String {
        if let display = profileStore?.profile?.displayName, !display.isEmpty {
            return display
        }
        if let username = profileStore?.profile?.username, !username.isEmpty {
            return username
        }
        return "Profile & Account"
    }

    var accountRowSubtitle: String {
        if let username = profileStore?.profile?.username, !username.isEmpty {
            return "@\(username) · Manage account"
        }
        return "Edit profile and manage account"
    }

    @ViewBuilder
    var guestAccountActionSection: some View {
        switch profileStore?.accountActionState {
        case .signedOut:
            Section { StatusPill(label: "Signed out and local account data cleared", tone: .healthy) }
        case .deleted:
            Section { StatusPill(label: "Account permanently deleted and local data cleared", tone: .healthy) }
        case .failed(let err):
            Section { StatusPill(label: err.message, tone: .critical) }
        case .idle, .working, .none:
            EmptyView()
        }
    }

    @ViewBuilder
    func sectionDestination(for section: ProfileHubSection) -> some View {
        switch section {
        case .inbox:
            inboxView
        case .account:
            if let profileStore {
                ProfileManagementView(
                    store: profileStore,
                    avatarUploadStore: avatarUploadStore,
                    isAuthConfigured: environment?.isSupabaseConfigured == true,
                    isSigningIn: isSigningIn,
                    onStartOAuthSignIn: onStartOAuthSignIn,
                    currentSession: currentSession,
                    resolveSession: resolveSession
                )
            } else {
                Text("Profile unavailable.").foregroundStyle(.secondary)
            }
        case .preferences:
            preferencesView
        case .contributions:
            contributionsView
        case .moderation:
            if let moderationStore {
                ModerationConsoleView(store: moderationStore, currentSession: currentSession)
            } else {
                Text("Moderation unavailable.").foregroundStyle(.secondary)
            }
        case .about:
            if let environment {
                AboutAndLegalView(environment: environment, appVersion: appVersion)
            } else {
                Text("About & Legal unavailable.").foregroundStyle(.secondary)
            }
        }
    }

    func profileHubRow(
        title: String,
        subtitle: String,
        systemImage: String,
        badgeText: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .foregroundStyle(.tint)
                    .frame(width: 36, height: 36)
                    .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let badgeText {
                    StatusPill(label: badgeText, tone: .healthy)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    func authErrorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            StatusPill(label: message, tone: .critical)
            if let onDismissAuthError {
                Button("Dismiss", action: onDismissAuthError)
                    .font(.caption.weight(.semibold))
            }
        }
    }

    func applyRequestedSection(_ section: ProfileHubSection?) {
        guard let section else { return }
        let canModerate = moderationStore?.accountSafety.canAccessModeration == true
        let allowed = section != .moderation || canModerate
        if allowed && (currentSession() != nil || section == .about) {
            activeSection = section
        }
        requestedSection.wrappedValue = nil
    }

    func resolvedSession() async -> StoredAuthSession? {
        if let resolveSession { return await resolveSession() }
        return currentSession()
    }
}
