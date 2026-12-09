import SwiftUI
import RhyviaAuth
import RhyviaCore
import RhyviaDesignSystem
import RhyviaNetworking

public enum ProfileHubSection: String, CaseIterable, Identifiable, Sendable {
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedSection: ProfileHubSection = .inbox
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
    private let onOpenDeepLink: (RhyviaDeepLink) -> Void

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
        VStack(spacing: 12) {
            if let authErrorMessage, !authErrorMessage.isEmpty {
                authErrorBanner(authErrorMessage)
            }
            if let banner = moderationStore?.accountSafety.restrictionBanner {
                StatusPill(label: banner, tone: .critical).padding(.horizontal, 16)
            }
            sectionPicker

            Group {
                switch selectedSection {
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
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: selectedSection)
        }
        .navigationTitle("Inbox & Profile")
        .onChange(of: requestedSection.wrappedValue) { _, newValue in
            applyRequestedSection(newValue)
        }
        .task(id: currentSession()?.userID ?? "guest") {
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

    @ViewBuilder
    private var sectionPicker: some View {
        let picker = Picker("Section", selection: $selectedSection) {
            ForEach(visibleSections) { section in
                let label = section == .inbox && notificationsStore.unreadCount > 0
                    ? "\(section.rawValue) (\(notificationsStore.unreadCount))"
                    : section.rawValue
                Text(label).tag(section)
            }
        }
        if dynamicTypeSize.isAccessibilitySize {
            picker
                .pickerStyle(.menu)
                .padding(.horizontal, 16)
        } else {
            picker
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
        }
    }

    private func authErrorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            StatusPill(label: message, tone: .critical)
            if let onDismissAuthError {
                Button("Dismiss", action: onDismissAuthError)
                    .font(.caption.weight(.semibold))
            }
        }
        .padding(.horizontal, 16)
    }

    private func applyRequestedSection(_ section: ProfileHubSection?) {
        guard let section else { return }
        if visibleSections.contains(section) {
            selectedSection = section
        }
        requestedSection.wrappedValue = nil
    }

    private var visibleSections: [ProfileHubSection] {
        let canModerate = moderationStore?.accountSafety.canAccessModeration == true
        return ProfileHubSection.allCases.filter { $0 != .moderation || canModerate }
    }

    private var inboxView: some View {
        List {
            Section {
                inboxToolbarActions
            }

            if let stale = notificationsStore.staleBanner {
                Section { StatusPill(label: stale, tone: .warning) }
            }

            if let err = notificationsStore.error {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        StatusPill(label: err.message, tone: .warning)
                        Button("Retry") {
                            Task { await notificationsStore.loadInitial(session: currentSession()) }
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }

            if notificationsStore.isLoading && notificationsStore.items.isEmpty {
                Section { ProgressView("Loading notifications...") }
            } else if notificationsStore.items.isEmpty {
                Section {
                    Text("No notifications yet. Replies, mentions, and moderation updates appear here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    ForEach(notificationsStore.items) { item in
                        Button {
                            Task {
                                if item.isUnread {
                                    _ = await notificationsStore.markItemRead(
                                        session: currentSession(),
                                        notificationID: item.id
                                    )
                                }
                                if let link = DeepLinkValidator.parse(item.deepLinkPath) {
                                    onOpenDeepLink(link)
                                }
                            }
                        } label: {
                            notificationRow(item)
                        }
                        .buttonStyle(.plain)
                    }
                    if notificationsStore.hasMore {
                        Button(notificationsStore.isLoadingMore ? "Loading..." : "Load More") {
                            Task { await notificationsStore.loadNextPage(session: currentSession()) }
                        }
                        .disabled(notificationsStore.isLoadingMore)
                    }
                }
            }
        }
        .refreshable {
            await notificationsStore.loadInitial(session: currentSession())
        }
    }
}

private extension ProfileHubView {
    func resolvedSession() async -> StoredAuthSession? {
        if let resolveSession { return await resolveSession() }
        return currentSession()
    }

    func notificationRow(_ item: NotificationItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(item.title)
                    .font(.subheadline.weight(item.isUnread ? .bold : .medium))
                Spacer()
                if item.isUnread {
                    StatusPill(label: "Unread", tone: .healthy)
                }
            }
            Text(item.body)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("\(item.type.label) · \(item.createdAt)")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
    }
}
