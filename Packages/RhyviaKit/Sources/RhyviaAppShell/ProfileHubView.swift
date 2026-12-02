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
    @State private var selectedSection: ProfileHubSection = .inbox
    @State private var pushSnapshot: PushLifecycleSnapshot = PushLifecycleSnapshot()
    private let notificationsStore: NotificationsStore
    private let contributionsStore: VenueContributionsStore
    private let profileStore: ProfileAndAccountStore?
    private let moderationStore: ModerationStore?
    private let pushActor: PushTokenLifecycleActor?
    private let environment: RhyviaEnvironment?
    private let appVersion: String
    private let currentSession: () -> StoredAuthSession?
    private let onOpenDeepLink: (RhyviaDeepLink) -> Void

    public init(
        notificationsStore: NotificationsStore,
        contributionsStore: VenueContributionsStore,
        profileStore: ProfileAndAccountStore? = nil,
        moderationStore: ModerationStore? = nil,
        pushActor: PushTokenLifecycleActor? = nil,
        environment: RhyviaEnvironment? = nil,
        appVersion: String = "0.1.0",
        currentSession: @escaping () -> StoredAuthSession? = { nil },
        onOpenDeepLink: @escaping (RhyviaDeepLink) -> Void = { _ in }
    ) {
        self.notificationsStore = notificationsStore
        self.contributionsStore = contributionsStore
        self.profileStore = profileStore
        self.moderationStore = moderationStore
        self.pushActor = pushActor
        self.environment = environment
        self.appVersion = appVersion
        self.currentSession = currentSession
        self.onOpenDeepLink = onOpenDeepLink
    }

    public var body: some View {
        VStack(spacing: 12) {
            if let banner = moderationStore?.accountSafety.restrictionBanner {
                StatusPill(label: banner, tone: .critical).padding(.horizontal, 16)
            }
            Picker("Section", selection: $selectedSection) {
                ForEach(visibleSections) { section in
                    let label = section == .inbox && notificationsStore.unreadCount > 0
                        ? "\(section.rawValue) (\(notificationsStore.unreadCount))"
                        : section.rawValue
                    Text(label).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)

            Group {
                switch selectedSection {
                case .inbox:
                    inboxView
                case .account:
                    if let profileStore {
                        ProfileManagementView(store: profileStore, currentSession: currentSession)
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
        }
        .navigationTitle("Inbox & Profile")
        .task {
            if let pushActor {
                pushSnapshot = await pushActor.refreshPermissionStatus()
            }
            if let session = currentSession() {
                await notificationsStore.loadInitial(session: session)
                await notificationsStore.loadPreferences(session: session)
                _ = await moderationStore?.refreshAuthority(session: session)
            }
        }
    }

    private var visibleSections: [ProfileHubSection] {
        let canModerate = moderationStore?.accountSafety.canAccessModeration == true
        return ProfileHubSection.allCases.filter { $0 != .moderation || canModerate }
    }

    private var inboxView: some View {
        List {
            Section {
                HStack {
                    Button(notificationsStore.unreadOnlyFilter ? "Show All" : "Unread Only") {
                        Task {
                            await notificationsStore.loadInitial(
                                session: currentSession(),
                                unreadOnly: !notificationsStore.unreadOnlyFilter
                            )
                        }
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    Button(notificationsStore.isMarkingAllRead ? "Marking..." : "Mark All Read") {
                        Task { _ = await notificationsStore.markAllRead(session: currentSession()) }
                    }
                    .disabled(notificationsStore.unreadCount == 0 || notificationsStore.isMarkingAllRead)
                }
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

    private func notificationRow(_ item: NotificationItem) -> some View {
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

private extension ProfileHubView {
    var preferencesView: some View {
        Form {
            Section("Device Push Status") {
                Text(pushStatusLabel)
                    .font(.subheadline)
                if pushSnapshot.shouldPromptPermission, let pushActor {
                    Button("Enable Push Notifications") {
                        Task {
                            pushSnapshot = await pushActor.requestPermissionIfEligible(session: currentSession())
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

            if let prefErr = notificationsStore.preferencesError {
                Section { StatusPill(label: prefErr.message, tone: .critical) }
            }

            if let prefs = notificationsStore.preferences {
                Section("Categories") {
                    preferenceToggle("Push Notifications", isOn: prefs.pushEnabled) { enabled in
                        updatePrefs { $0.pushEnabled = enabled }
                    }
                    preferenceToggle(
                        "Forum Replies",
                        isOn: prefs.forumReplies,
                        disabled: !prefs.pushEnabled
                    ) { isEnabled in
                        updatePrefs { $0.forumReplies = isEnabled }
                    }
                    preferenceToggle(
                        "Forum Mentions",
                        isOn: prefs.forumMentions,
                        disabled: !prefs.pushEnabled
                    ) { isEnabled in
                        updatePrefs { $0.forumMentions = isEnabled }
                    }
                    preferenceToggle(
                        "Venue Updates",
                        isOn: prefs.venueUpdates,
                        disabled: !prefs.pushEnabled
                    ) { isEnabled in
                        updatePrefs { $0.venueUpdates = isEnabled }
                    }
                    preferenceToggle(
                        "Problem Report Updates",
                        isOn: prefs.reportUpdates,
                        disabled: !prefs.pushEnabled
                    ) { isEnabled in
                        updatePrefs { $0.reportUpdates = isEnabled }
                    }
                }
                Section("Account Security") {
                    Text("Account security notices are mandatory and always delivered in-app.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    Text("Sign in to manage notification preferences.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    var contributionsView: some View {
        List {
            if let err = contributionsStore.historyError {
                Section { StatusPill(label: err.message, tone: .warning) }
            }
            Section("Problem Reports (\(contributionsStore.myProblemReports.count))") {
                if contributionsStore.myProblemReports.isEmpty {
                    Text("No problem reports submitted yet.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(contributionsStore.myProblemReports) { report in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(report.title).font(.subheadline.weight(.semibold))
                            Text("\(report.category.label) · \(report.severity.label) · \(report.status.label)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let note = report.resolutionNote, !note.isEmpty {
                                Text("Moderator note: \(note)").font(.caption)
                            }
                        }
                    }
                }
            }
            Section("Venue Change Requests (\(contributionsStore.myVenueChangeRequests.count))") {
                if contributionsStore.myVenueChangeRequests.isEmpty {
                    Text("No venue change requests submitted yet.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(contributionsStore.myVenueChangeRequests) { req in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(req.requestType.label).font(.subheadline.weight(.semibold))
                            Text(req.reason).font(.caption)
                            Text("Status: \(req.status.label)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            if let note = req.reviewNote, !note.isEmpty {
                                Text("Review note: \(note)").font(.caption)
                            }
                        }
                    }
                }
            }
        }
        .refreshable {
            await contributionsStore.loadContributionHistory(session: currentSession())
        }
        .task {
            if let session = currentSession() {
                await contributionsStore.loadContributionHistory(session: session)
            }
        }
    }

    var pushStatusLabel: String {
        switch pushSnapshot.permissionStatus {
        case .granted:
            return pushSnapshot.isRegisteredForActiveSession ? "Device push active" : "Permission granted"
        case .denied:
            return "Push permission denied (enable in iOS Settings)"
        case .notDetermined:
            return "Push notifications not yet enabled"
        case .unavailable:
            return "Push delivery unavailable in this build"
        }
    }

    func preferenceToggle(
        _ title: String,
        isOn: Bool,
        disabled: Bool = false,
        onChange: @escaping (Bool) -> Void
    ) -> some View {
        Toggle(title, isOn: Binding(get: { isOn }, set: onChange))
            .disabled(disabled || notificationsStore.isSavingPreferences)
    }

    func updatePrefs(_ mutate: @escaping (inout NotificationPreferences) -> Void) {
        Task {
            _ = await notificationsStore.updatePreferences(session: currentSession(), mutate: mutate)
        }
    }
}
