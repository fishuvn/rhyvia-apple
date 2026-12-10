import Foundation
import Observation
import RhyviaAuth
import RhyviaCore
import RhyviaNetworking

@MainActor
@Observable
public final class NotificationsStore {
    public private(set) var activeUserID: String?
    public private(set) var items: [NotificationItem] = []
    public private(set) var unreadOnlyFilter = false
    public private(set) var isLoading = false
    public private(set) var isLoadingMore = false
    public private(set) var hasMore = false
    public private(set) var isMarkingAllRead = false
    public private(set) var error: AppError?
    public private(set) var staleBanner: String?
    public private(set) var preferences: NotificationPreferences?
    public private(set) var isLoadingPreferences = false
    public private(set) var isSavingPreferences = false
    public private(set) var preferencesError: AppError?

    public var unreadCount: Int {
        items.filter(\.isUnread).count
    }

    private let remote: any NotificationRemoteDataSource
    private let pageSize: Int
    private let nowISO: @Sendable () -> String
    private let clock: @Sendable () -> TimeInterval
    private var sessionGeneration: UInt64 = 0

    public init(
        remote: any NotificationRemoteDataSource,
        pageSize: Int = 25,
        nowISO: @escaping @Sendable () -> String = { ISO8601DateFormatter().string(from: Date()) },
        clock: @escaping @Sendable () -> TimeInterval = { Date().timeIntervalSince1970 }
    ) {
        self.remote = remote
        self.pageSize = pageSize
        self.nowISO = nowISO
        self.clock = clock
    }

    public func syncSession(_ session: StoredAuthSession?) {
        let validUID = validSession(session)?.userID
        if validUID != activeUserID {
            sessionGeneration &+= 1
            activeUserID = validUID
            items = []
            unreadOnlyFilter = false
            isLoading = false
            isLoadingMore = false
            hasMore = false
            isMarkingAllRead = false
            error = nil
            staleBanner = nil
            preferences = nil
            isLoadingPreferences = false
            isSavingPreferences = false
            preferencesError = nil
        }
    }

    public func loadInitial(session: StoredAuthSession?, unreadOnly: Bool? = nil) async {
        syncSession(session)
        let targetUnreadOnly = unreadOnly ?? unreadOnlyFilter
        unreadOnlyFilter = targetUnreadOnly
        guard let valid = validSession(session) else {
            error = AppError(code: .unauthenticated, message: "Sign in to view notifications.")
            isLoading = false
            return
        }
        let generation = sessionGeneration
        isLoading = true
        error = nil
        staleBanner = nil
        let outcome = await remote.fetchNotifications(
            accessToken: valid.accessToken,
            limit: pageSize,
            offset: 0,
            unreadOnly: targetUnreadOnly
        )
        guard sessionGeneration == generation else { return }
        switch outcome {
        case .success(let fetched):
            items = fetched
            hasMore = fetched.count >= pageSize
            error = nil
            staleBanner = nil
        case .failure(let err):
            if err.code == .unavailable && !items.isEmpty {
                error = nil
                staleBanner = "Offline — showing last loaded notifications."
            } else {
                error = err
            }
        }
        isLoading = false
    }

    public func loadNextPage(session: StoredAuthSession?) async {
        guard !isLoading, !isLoadingMore, hasMore else { return }
        guard let valid = validSession(session) else { return }
        let generation = sessionGeneration
        isLoadingMore = true
        let outcome = await remote.fetchNotifications(
            accessToken: valid.accessToken,
            limit: pageSize,
            offset: items.count,
            unreadOnly: unreadOnlyFilter
        )
        guard sessionGeneration == generation else { return }
        switch outcome {
        case .success(let fetched):
            let existingIDs = Set(items.map(\.id))
            items.append(contentsOf: fetched.filter { !existingIDs.contains($0.id) })
            hasMore = fetched.count >= pageSize
        case .failure(let err):
            error = err
        }
        isLoadingMore = false
    }

    @discardableResult
    public func markItemRead(session: StoredAuthSession?, notificationID: String) async -> Result<Void, AppError> {
        guard let valid = validSession(session) else {
            return .failure(AppError(code: .unauthenticated, message: "Sign in to continue."))
        }
        guard let existing = items.first(where: { $0.id == notificationID }), existing.isUnread else {
            return .success(())
        }
        let timestamp = nowISO()
        let outcome = await remote.markNotificationRead(
            accessToken: valid.accessToken,
            notificationID: notificationID,
            readAtISO: timestamp
        )
        switch outcome {
        case .success:
            let updated = items.map { item in
                item.id == notificationID ? item.markedRead(at: timestamp) : item
            }
            items = unreadOnlyFilter ? updated.filter(\.isUnread) : updated
            error = nil
        case .failure(let err):
            error = err
        }
        return outcome
    }

    @discardableResult
    public func markAllRead(session: StoredAuthSession?) async -> Result<Int, AppError> {
        guard let valid = validSession(session) else {
            return .failure(AppError(code: .unauthenticated, message: "Sign in to continue."))
        }
        if isMarkingAllRead { return .success(0) }
        isMarkingAllRead = true
        error = nil
        let outcome = await remote.markAllNotificationsRead(accessToken: valid.accessToken)
        switch outcome {
        case .success:
            let timestamp = nowISO()
            let updated = items.map { $0.isUnread ? $0.markedRead(at: timestamp) : $0 }
            items = unreadOnlyFilter ? [] : updated
        case .failure(let err):
            error = err
        }
        isMarkingAllRead = false
        return outcome
    }

    public func loadPreferences(session: StoredAuthSession?) async {
        syncSession(session)
        guard let valid = validSession(session) else {
            preferencesError = AppError(code: .unauthenticated, message: "Sign in to manage preferences.")
            isLoadingPreferences = false
            return
        }
        let generation = sessionGeneration
        isLoadingPreferences = true
        preferencesError = nil
        let outcome = await remote.fetchNotificationPreferences(
            accessToken: valid.accessToken,
            userID: valid.userID
        )
        guard sessionGeneration == generation else { return }
        switch outcome {
        case .success(let loaded):
            preferences = loaded
            preferencesError = nil
        case .failure(let err):
            preferencesError = err
        }
        isLoadingPreferences = false
    }

    /// Optimistically updates preferences and rolls back automatically on network/server failure.
    @discardableResult
    public func updatePreferences(
        session: StoredAuthSession?,
        mutate: (inout NotificationPreferences) -> Void
    ) async -> Result<NotificationPreferences, AppError> {
        guard let valid = validSession(session) else {
            return .failure(AppError(code: .unauthenticated, message: "Sign in to continue."))
        }
        let previous = preferences ?? NotificationPreferences(userID: valid.userID)
        var next = previous
        mutate(&next)
        preferences = next
        isSavingPreferences = true
        preferencesError = nil

        let outcome = await remote.upsertNotificationPreferences(
            accessToken: valid.accessToken,
            preferences: next
        )
        switch outcome {
        case .success(let saved):
            preferences = saved
            preferencesError = nil
        case .failure(let err):
            preferences = previous
            preferencesError = err
        }
        isSavingPreferences = false
        return outcome
    }

    private func validSession(_ session: StoredAuthSession?) -> StoredAuthSession? {
        guard let session, !session.isExpired(nowEpochSec: clock()) else { return nil }
        return session
    }
}
