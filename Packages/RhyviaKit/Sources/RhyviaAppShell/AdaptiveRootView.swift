import SwiftUI
import RhyviaAuth
import RhyviaCore
import RhyviaDesignSystem
import RhyviaNetworking
import RhyviaPersistence

public enum TopLevelDestination: String, CaseIterable, Identifiable, Sendable {
    case map
    case games
    case songs
    case community
    case profile

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .map: "Map"
        case .games: "Games"
        case .songs: "Songs"
        case .community: "Community"
        case .profile: "Profile"
        }
    }

    public var symbolName: String {
        switch self {
        case .map: "map"
        case .games: "gamecontroller"
        case .songs: "music.note.list"
        case .community: "bubble.left.and.bubble.right"
        case .profile: "person.crop.circle"
        }
    }

    public var milestoneTarget: String {
        switch self {
        case .map: "M3"
        case .games, .songs: "M2"
        case .community, .profile: "M5"
        }
    }
}

/// Adaptive iPhone (`TabView`) and iPad (`NavigationSplitView`) root shell.
public struct AdaptiveRootView<MapCanvas: View>: View {
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @State private var navigationState: RootNavigationState
    @State private var catalogStore: CatalogFeatureStore
    @State private var venueStore: VenueDiscoveryStore
    @State private var notificationsStore: NotificationsStore
    @State private var contributionsStore: VenueContributionsStore
    @State private var forumStore: ForumStore
    @State private var profileStore: ProfileAndAccountStore
    @State private var moderationStore: ModerationStore
    @State private var venuePhotoUploadStore: MediaUploadStore
    @State private var avatarUploadStore: MediaUploadStore
    @State private var launchGateStore: LaunchGateStore
    @State private var isLaunchingOAuth = false
    private let environment: RhyviaEnvironment
    private let appVersion: String
    private let pushActor: PushTokenLifecycleActor?
    private let authCoordinator: AuthSessionCoordinator?
    private let currentSessionOverride: () -> StoredAuthSession?
    private let incomingDeepLink: Binding<RhyviaDeepLink?>
    private let mapCanvas: (VenueMapCanvasProps) -> MapCanvas

    public init(
        environment: RhyviaEnvironment,
        appVersion: String = RhyviaAppVersion.resolve(),
        appBuild: Int = RhyviaAppVersion.resolveBuild(),
        metaFetcher: (@Sendable () async -> Result<MobileMetaResponse, AppError>)? = nil,
        catalogRepository: (any CatalogRepositoryProtocol)? = nil,
        venueRepository: (any VenueRepositoryProtocol)? = nil,
        locationProvider: (any OneShotLocationProviding)? = nil,
        notificationRemote: (any NotificationRemoteDataSource)? = nil,
        contributionRemote: (any ContributionRemoteDataSource)? = nil,
        forumRemote: (any ForumRemoteDataSource)? = nil,
        profileRemote: (any ProfileRemoteDataSource)? = nil,
        accountRemote: (any AccountLifecycleRemoteDataSource)? = nil,
        moderationRemote: (any ModerationRemoteDataSource)? = nil,
        mediaRemote: (any MediaRemoteDataSource)? = nil,
        pushActor: PushTokenLifecycleActor? = nil,
        authCoordinator: AuthSessionCoordinator? = nil,
        navigationState: RootNavigationState? = nil,
        incomingDeepLink: Binding<RhyviaDeepLink?> = .constant(nil),
        currentSession: @escaping () -> StoredAuthSession? = { nil },
        @ViewBuilder mapCanvas: @escaping (VenueMapCanvasProps) -> MapCanvas
    ) {
        self.environment = environment
        self.appVersion = appVersion
        self.pushActor = pushActor
        self.authCoordinator = authCoordinator
        self.incomingDeepLink = incomingDeepLink
        self.currentSessionOverride = currentSession
        self.mapCanvas = mapCanvas

        let sharedStore = AdaptiveRootDependencies.makeSharedCacheStore()
        let overrides = AdaptiveRootRemoteOverrides(
            catalogRepository: catalogRepository, venueRepository: venueRepository,
            notificationRemote: notificationRemote, contributionRemote: contributionRemote,
            forumRemote: forumRemote, profileRemote: profileRemote,
            accountRemote: accountRemote, moderationRemote: moderationRemote, mediaRemote: mediaRemote
        )
        let repos = AdaptiveRootDependencies.resolve(
            environment: environment, appVersion: appVersion, sharedStore: sharedStore, overrides: overrides
        )
        let venueUpload = MediaUploadStore(remote: repos.media, preparer: NativeImagePreparer())
        let avatarUpload = MediaUploadStore(remote: repos.media, preparer: NativeImagePreparer())
        let provider = locationProvider ?? CoreLocationOneShotProvider()

        _navigationState = State(initialValue: navigationState ?? RootNavigationState())
        _catalogStore = State(initialValue: CatalogFeatureStore(repository: repos.catalog))
        _venueStore = State(initialValue: VenueDiscoveryStore(repository: repos.venue, locationProvider: provider))
        _notificationsStore = State(initialValue: NotificationsStore(remote: repos.notification))
        _contributionsStore = State(initialValue: VenueContributionsStore(remote: repos.contribution))
        _forumStore = State(initialValue: ForumStore(remote: repos.forum, cache: sharedStore))
        _venuePhotoUploadStore = State(initialValue: venueUpload)
        _avatarUploadStore = State(initialValue: avatarUpload)
        _profileStore = State(initialValue: Self.makeProfileStore(
            deps: repos, cache: sharedStore, pushActor: pushActor, authCoordinator: authCoordinator,
            onAccountMediaReset: {
                venueUpload.resetForAccountSwitch()
                avatarUpload.resetForAccountSwitch()
            }
        ))
        _moderationStore = State(
            initialValue: ModerationStore(moderationRemote: repos.moderation, profileRemote: repos.profile)
        )
        let metaClient = MetaAPIClient(environment: environment, appVersion: appVersion)
        let resolvedMetaFetcher = metaFetcher ?? { await metaClient.fetchMeta() }
        _launchGateStore = State(
            initialValue: LaunchGateStore(currentBuild: appBuild, fetchMeta: resolvedMetaFetcher)
        )
    }

    private var activeSession: StoredAuthSession? {
        if let authCoordinator {
            return authCoordinator.currentSession
        }
        return currentSessionOverride()
    }

    public var body: some View {
        Group {
            if launchGateStore.isBlocking {
                LaunchGateBlockingOverlayView(store: launchGateStore)
            } else {
                VStack(spacing: 0) {
                    LaunchGateBannerView(store: launchGateStore)
                    #if os(iOS)
                    if sizeClass == .regular {
                        iPadSplitShell
                    } else {
                        iPhoneTabShell
                    }
                    #else
                    iPadSplitShell
                    #endif
                }
            }
        }
        .tint(RhyviaColor.terracotta)
        .onChange(of: launchGateStore.mapStyles) { _, newStyles in
            if let newStyles {
                venueStore.applyMapStyles(newStyles)
            }
        }
        .onChange(of: incomingDeepLink.wrappedValue) { _, newValue in
            if let link = newValue {
                handleDeepLink(link)
                incomingDeepLink.wrappedValue = nil
            }
        }
        .onChange(of: authCoordinator?.state) { _, _ in
            Task { await syncStoresForActiveSession() }
        }
        .task {
            await launchGateStore.refresh()
            if let styles = launchGateStore.mapStyles {
                venueStore.applyMapStyles(styles)
            }
            await syncStoresForActiveSession()
            if let link = incomingDeepLink.wrappedValue {
                handleDeepLink(link)
                incomingDeepLink.wrappedValue = nil
            }
            if catalogStore.allGames.isEmpty {
                await catalogStore.loadGames(forceRefresh: false)
            }
        }
    }

    private var iPhoneTabShell: some View {
        TabView(selection: $navigationState.selectedDestination) {
            ForEach(TopLevelDestination.allCases) { destination in
                NavigationStack {
                    destinationContent(for: destination)
                }
                .tabItem {
                    Label(destination.title, systemImage: destination.symbolName)
                }
                .tag(destination)
            }
        }
    }

    private var splitSelection: Binding<TopLevelDestination?> {
        Binding(
            get: { navigationState.selectedDestination },
            set: { newValue in
                if let newValue {
                    navigationState.selectedDestination = newValue
                }
            }
        )
    }

    private var iPadSplitShell: some View {
        NavigationSplitView {
            List(TopLevelDestination.allCases, selection: splitSelection) { destination in
                NavigationLink(value: destination) {
                    Label(destination.title, systemImage: destination.symbolName)
                }
            }
            .navigationTitle("RHYVIA")
        } detail: {
            NavigationStack {
                destinationContent(for: navigationState.selectedDestination)
            }
        }
        .navigationSplitViewStyle(.balanced)
    }
}

private extension AdaptiveRootView {
    @ViewBuilder
    func destinationContent(for destination: TopLevelDestination) -> some View {
        let sessionProvider: () -> StoredAuthSession? = { activeSession }
        switch destination {
        case .map:
            VenueDiscoveryView(
                store: venueStore,
                games: catalogStore.allGames.isEmpty ? CanonicalGamesCatalog.defaultGames : catalogStore.allGames,
                contributionsStore: contributionsStore,
                mediaUploadStore: venuePhotoUploadStore,
                currentSession: sessionProvider,
                mapCanvas: mapCanvas
            )
        case .games:
            GamesDirectoryView(store: catalogStore) { game in
                navigationState.selectedDestination = .songs
                Task { await catalogStore.openGameSongs(slug: game.slug) }
            }
        case .songs:
            SongsBrowserView(store: catalogStore)
        case .profile:
            ProfileHubView(
                notificationsStore: notificationsStore,
                contributionsStore: contributionsStore,
                profileStore: profileStore,
                moderationStore: moderationStore,
                avatarUploadStore: avatarUploadStore,
                pushActor: pushActor,
                environment: environment,
                appVersion: appVersion,
                requestedSection: $navigationState.requestedProfileSection,
                authErrorMessage: authCoordinator?.authErrorMessage,
                onDismissAuthError: { authCoordinator?.clearAuthNotices() },
                isSigningIn: isLaunchingOAuth,
                onStartOAuthSignIn: { provider in
                    Task { await startOAuthSignIn(provider: provider) }
                },
                currentSession: sessionProvider,
                resolveSession: resolveValidSession,
                onOpenDeepLink: handleDeepLink
            )
        case .community:
            ForumDiscoveryView(
                store: forumStore,
                moderationStore: moderationStore,
                currentSession: sessionProvider,
                resolveSession: resolveValidSession
            )
        }
    }

    func handleDeepLink(_ deepLink: RhyviaDeepLink) {
        navigationState.applyDeepLink(
            deepLink,
            venueStore: venueStore,
            forumStore: forumStore,
            session: activeSession
        )
    }

    func startOAuthSignIn(provider: OAuthProvider) async {
        guard let authCoordinator, !isLaunchingOAuth else { return }
        isLaunchingOAuth = true
        defer { isLaunchingOAuth = false }
        guard let authorizeURL = try? await authCoordinator.beginOAuthSignIn(
            provider: provider,
            environment: environment
        ) else { return }
        let launcher = WebAuthSessionLauncher()
        if let callbackURL = try? await launcher.start(
            url: authorizeURL,
            callbackScheme: environment.oauthCallbackScheme
        ) {
            _ = await authCoordinator.handleIncomingCallback(callbackURL)
        }
    }

    func resolveValidSession() async -> StoredAuthSession? {
        if let authCoordinator {
            return await authCoordinator.ensureValidSession()
        }
        return activeSession
    }

    func syncStoresForActiveSession() async {
        let session: StoredAuthSession?
        if let authCoordinator, authCoordinator.currentSession != nil {
            session = await authCoordinator.ensureValidSession()
        } else {
            session = activeSession
        }
        venuePhotoUploadStore.syncSession(session)
        avatarUploadStore.syncSession(session)
        forumStore.syncSession(session)
        notificationsStore.syncSession(session)
        contributionsStore.syncSession(session)
        moderationStore.syncSession(session)
        await profileStore.syncSession(session)
        if let pushActor {
            _ = await pushActor.syncSession(session)
        }
    }

    static func makeProfileStore(
        deps: AdaptiveRootDependencies,
        cache: RhyviaCacheStore?,
        pushActor: PushTokenLifecycleActor?,
        authCoordinator: AuthSessionCoordinator?,
        onAccountMediaReset: (@MainActor () -> Void)? = nil
    ) -> ProfileAndAccountStore {
        ProfileAndAccountStore(
            profileRemote: deps.profile,
            accountRemote: deps.account,
            cache: cache,
            performLocalSignOut: { session in
                if let authCoordinator {
                    await authCoordinator.signOut { captured in
                        if let pushActor {
                            _ = await pushActor.cleanupBeforeSignOut(session: captured)
                        }
                    }
                } else {
                    if let pushActor {
                        _ = await pushActor.cleanupBeforeSignOut(session: session)
                    }
                    await KeychainTokenStore().clearAll()
                }
            },
            mediaImageCache: .shared,
            onAccountMediaReset: onAccountMediaReset
        )
    }
}

public extension AdaptiveRootView where MapCanvas == VenueMapFallbackCanvas {
    init(
        environment: RhyviaEnvironment,
        catalogRepository: (any CatalogRepositoryProtocol)? = nil,
        venueRepository: (any VenueRepositoryProtocol)? = nil,
        locationProvider: (any OneShotLocationProviding)? = nil,
        authCoordinator: AuthSessionCoordinator? = nil,
        navigationState: RootNavigationState? = nil
    ) {
        self.init(
            environment: environment,
            catalogRepository: catalogRepository,
            venueRepository: venueRepository,
            locationProvider: locationProvider,
            authCoordinator: authCoordinator,
            navigationState: navigationState
        ) { props in
            VenueMapFallbackCanvas(props: props)
        }
    }
}
