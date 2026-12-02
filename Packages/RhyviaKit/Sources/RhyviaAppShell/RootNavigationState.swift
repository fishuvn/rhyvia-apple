import Foundation
import Observation
import RhyviaAuth
import RhyviaCore
import RhyviaNetworking
import RhyviaPersistence

/// Observable root navigation coordinator enabling deterministic deep-link routing
/// across iPhone (`TabView`) and iPad (`NavigationSplitView`) plus unit testability.
@MainActor
@Observable
public final class RootNavigationState {
    public var selectedDestination: TopLevelDestination = .map
    public var requestedProfileSection: ProfileHubSection?
    public private(set) var lastHandledDeepLink: RhyviaDeepLink?

    public init(initialDestination: TopLevelDestination = .map) {
        self.selectedDestination = initialDestination
    }

    public static func resolveProfileSection(for tab: String?) -> ProfileHubSection? {
        switch tab?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "contributions":
            return .contributions
        case "notifications":
            return .inbox
        case "security":
            return .account
        default:
            return nil
        }
    }

    public func applyDeepLink(
        _ deepLink: RhyviaDeepLink,
        venueStore: VenueDiscoveryStore,
        forumStore: ForumStore,
        session: StoredAuthSession?
    ) {
        lastHandledDeepLink = deepLink
        switch deepLink {
        case .map:
            selectedDestination = .map
        case .venueDetail(let slug):
            selectedDestination = .map
            venueStore.openVenueDetail(slug: slug, forceRefresh: false)
        case .songs:
            selectedDestination = .songs
        case .forumThread(let threadID, let postID):
            selectedDestination = .community
            Task {
                await forumStore.openThread(threadID: threadID, targetPostID: postID, session: session)
            }
        case .profile(let tab):
            selectedDestination = .profile
            if let mapped = Self.resolveProfileSection(for: tab) {
                requestedProfileSection = mapped
            }
        }
    }
}

struct AdaptiveRootRemoteOverrides {
    let catalogRepository: (any CatalogRepositoryProtocol)?
    let venueRepository: (any VenueRepositoryProtocol)?
    let notificationRemote: (any NotificationRemoteDataSource)?
    let contributionRemote: (any ContributionRemoteDataSource)?
    let forumRemote: (any ForumRemoteDataSource)?
    let profileRemote: (any ProfileRemoteDataSource)?
    let accountRemote: (any AccountLifecycleRemoteDataSource)?
    let moderationRemote: (any ModerationRemoteDataSource)?
    let mediaRemote: (any MediaRemoteDataSource)?
}

struct AdaptiveRootDependencies {
    let catalog: any CatalogRepositoryProtocol
    let venue: any VenueRepositoryProtocol
    let notification: any NotificationRemoteDataSource
    let contribution: any ContributionRemoteDataSource
    let forum: any ForumRemoteDataSource
    let profile: any ProfileRemoteDataSource
    let account: any AccountLifecycleRemoteDataSource
    let moderation: any ModerationRemoteDataSource
    let media: any MediaRemoteDataSource

    static func resolve(
        environment: RhyviaEnvironment,
        appVersion: String,
        sharedStore: RhyviaCacheStore?,
        overrides: AdaptiveRootRemoteOverrides
    ) -> AdaptiveRootDependencies {
        let catalogRepo: any CatalogRepositoryProtocol = overrides.catalogRepository ?? DefaultCatalogRepository(
            remote: CatalogAPIClient(environment: environment, appVersion: appVersion),
            cache: sharedStore ?? EphemeralCatalogCache(),
            environment: environment
        )
        let venueRepo: any VenueRepositoryProtocol = overrides.venueRepository ?? DefaultVenueRepository(
            remote: VenueAPIClient(environment: environment, appVersion: appVersion),
            cache: sharedStore ?? EphemeralVenueCache()
        )
        let defaultProfile = ProfileAndAccountAPIClient(environment: environment, appVersion: appVersion)
        return AdaptiveRootDependencies(
            catalog: catalogRepo,
            venue: venueRepo,
            notification: overrides.notificationRemote
                ?? NotificationAPIClient(environment: environment, appVersion: appVersion),
            contribution: overrides.contributionRemote
                ?? ContributionAPIClient(environment: environment, appVersion: appVersion),
            forum: overrides.forumRemote ?? ForumAPIClient(environment: environment, appVersion: appVersion),
            profile: overrides.profileRemote ?? defaultProfile,
            account: overrides.accountRemote ?? defaultProfile,
            moderation: overrides.moderationRemote
                ?? ModerationAPIClient(environment: environment, appVersion: appVersion),
            media: overrides.mediaRemote ?? MediaAPIClient(environment: environment, appVersion: appVersion)
        )
    }

    static func makeSharedCacheStore() -> RhyviaCacheStore? {
        if let container = try? RhyviaCacheStore.makeContainer(inMemory: false) {
            return RhyviaCacheStore(modelContainer: container)
        }
        if let fallback = try? RhyviaCacheStore.makeContainer(inMemory: true) {
            return RhyviaCacheStore(modelContainer: fallback)
        }
        return nil
    }
}

actor EphemeralCatalogCache: CatalogCacheProtocol {
    func readGames(now: Date) -> CachedGamesSnapshot {
        CachedGamesSnapshot(games: [], cachedAt: nil, isStale: true)
    }

    func saveGames(_ games: [Game], fetchedAt: Date, cachedAt: Date) -> Bool { false }
    func upsertSongs(_ songs: [Song], accessedAt: Date, fetchedAt: Date) {}
    func touchSong(id: String, accessedAt: Date) {}
    func readSong(id: String) -> Song? { nil }
    func queryCachedSongs(_ query: SongSearchQuery) -> SongSearchResponse { SongSearchResponse() }
    func songCount() -> Int { 0 }
    func chartCount() -> Int { 0 }
}

actor EphemeralVenueCache: VenueCacheProtocol {
    func upsertViewportVenues(_ venues: [VenueSummary], fetchedAt: Date, accessedAt: Date) {}
    func readViewportVenues(bounds: ViewportBounds, now: Date) -> CachedVenueListSnapshot {
        CachedVenueListSnapshot(venues: [], fetchedAt: nil, isStale: true)
    }
    func readNearbyCachedVenues(lat: Double, lng: Double, radiusKm: Double, now: Date) -> CachedVenueListSnapshot {
        CachedVenueListSnapshot(venues: [], fetchedAt: nil, isStale: true)
    }
    func saveRecentVenueDetail(_ detail: PublicVenueDetailResponse, fetchedAt: Date, viewedAt: Date) {}
    func readRecentVenueDetail(slug: String, now: Date) -> CachedVenueDetailSnapshot? { nil }
    func viewportVenueCount() -> Int { 0 }
    func recentVenueCount() -> Int { 0 }
}
