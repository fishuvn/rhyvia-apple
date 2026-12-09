import Foundation
import Observation
import RhyviaAuth
import RhyviaCore
import RhyviaNetworking
import RhyviaPersistence

public enum ProfileSaveState: Equatable, Sendable {
    case idle
    case saving
    case saved
    case failed(AppError)
}

public enum AccountActionState: Equatable, Sendable {
    case idle
    case working
    case signedOut
    case deleted(AccountDeletionResult)
    case failed(AppError)
}

@MainActor
@Observable
public final class ProfileAndAccountStore {
    public private(set) var activeUserID: String?
    public private(set) var profile: UserProfile?
    public var draft: ProfileEditDraft?
    public private(set) var isLoading: Bool = false
    public private(set) var staleBanner: String?
    public private(set) var loadError: AppError?
    public private(set) var saveState: ProfileSaveState = .idle
    public private(set) var accountActionState: AccountActionState = .idle

    private let profileRemote: any ProfileRemoteDataSource
    private let accountRemote: any AccountLifecycleRemoteDataSource
    private let cache: (any ForumCacheProtocol)?
    private let mediaImageCache: MediaImageCache
    private let onAccountMediaReset: (@MainActor () -> Void)?
    private let performLocalSignOut: @Sendable (StoredAuthSession?) async -> Void
    private let clock: @Sendable () -> Date
    private var sessionGeneration: UInt64 = 0

    public init(
        profileRemote: any ProfileRemoteDataSource,
        accountRemote: any AccountLifecycleRemoteDataSource,
        cache: (any ForumCacheProtocol)? = nil,
        performLocalSignOut: @escaping @Sendable (StoredAuthSession?) async -> Void = { _ in },
        clock: @escaping @Sendable () -> Date = { Date() },
        mediaImageCache: MediaImageCache = .shared,
        onAccountMediaReset: (@MainActor () -> Void)? = nil
    ) {
        self.profileRemote = profileRemote
        self.accountRemote = accountRemote
        self.cache = cache
        self.mediaImageCache = mediaImageCache
        self.onAccountMediaReset = onAccountMediaReset
        self.performLocalSignOut = performLocalSignOut
        self.clock = clock
    }

    public func syncSession(_ session: StoredAuthSession?) async {
        let validUID = validSession(session)?.userID
        if let prevUID = activeUserID, validUID != prevUID {
            sessionGeneration &+= 1
            try? await cache?.wipeAccountScopedData()
            await clearMediaCaches()
            resetState(activeUserID: validUID)
        } else if activeUserID == nil, let validUID {
            sessionGeneration &+= 1
            activeUserID = validUID
        }
    }

    public func loadProfile(session: StoredAuthSession?) async {
        await syncSession(session)
        guard let valid = validSession(session) else {
            isLoading = false
            loadError = AppError(code: .unauthenticated, message: "Sign in to view your profile.", retryable: false)
            return
        }
        let generation = sessionGeneration
        isLoading = true
        loadError = nil
        let res = await profileRemote.fetchMyProfile(accessToken: valid.accessToken, userID: valid.userID)
        guard sessionGeneration == generation else { return }
        switch res {
        case .success(let fetched):
            try? await cache?.saveAccountProfile(fetched, cachedAt: clock())
            profile = fetched
            if draft == nil { draft = ProfileEditDraft.fromProfile(fetched) }
            isLoading = false
            staleBanner = nil
            loadError = nil
        case .failure(let appError):
            let cached = await cache?.readAccountProfile(userID: valid.userID) ?? profile
            profile = cached
            if draft == nil, let cached { draft = ProfileEditDraft.fromProfile(cached) }
            isLoading = false
            staleBanner = cached == nil ? nil : "Offline · showing cached profile"
            loadError = cached == nil ? appError : nil
        }
    }

    @discardableResult
    public func saveProfile(session: StoredAuthSession?) async -> Result<UserProfile, AppError> {
        await syncSession(session)
        guard let activeDraft = draft else {
            let err = AppError(code: .validationError, message: "No profile edits to save.", retryable: false)
            saveState = .failed(err)
            return .failure(err)
        }
        guard let valid = validSession(session) else {
            let err = AppError(code: .unauthenticated, message: "Sign in to save profile changes.", retryable: false)
            saveState = .failed(err)
            return .failure(err)
        }
        if let msg = activeDraft.validate() {
            let err = AppError(code: .validationError, message: msg, retryable: false)
            saveState = .failed(err)
            return .failure(err)
        }
        saveState = .saving
        let res = await profileRemote.updateMyProfile(
            accessToken: valid.accessToken,
            userID: valid.userID,
            draft: activeDraft
        )
        switch res {
        case .success(let updated):
            try? await cache?.saveAccountProfile(updated, cachedAt: clock())
            profile = updated
            draft = ProfileEditDraft.fromProfile(updated)
            saveState = .saved
            staleBanner = nil
            return .success(updated)
        case .failure(let appError):
            saveState = .failed(appError)
            return .failure(appError)
        }
    }

    /// Signs out locally (revoking push token and wiping Keychain + cached profile) without deleting server account.
    public func signOut(session: StoredAuthSession?) async {
        sessionGeneration &+= 1
        accountActionState = .working
        await performLocalSignOut(session)
        try? await cache?.wipeAccountScopedData()
        await clearMediaCaches()
        resetState(activeUserID: nil)
        accountActionState = .signedOut
    }

    /// Permanently deletes account via `POST /functions/v1/account-delete`.
    /// Clears local session/caches ONLY after server confirms deletion.
    @discardableResult
    public func deleteAccount(
        session: StoredAuthSession?,
        confirmationText: String
    ) async -> Result<AccountDeletionResult, AppError> {
        guard let valid = validSession(session) else {
            let err = AppError(
                code: .unauthenticated,
                message: "Sign in again to delete your account.",
                retryable: false
            )
            accountActionState = .failed(err)
            return .failure(err)
        }
        guard AccountDeletionContract.isConfirmationValid(confirmationText) else {
            let err = AppError(
                code: .validationError,
                message: "Type DELETE to confirm account deletion.",
                retryable: false
            )
            accountActionState = .failed(err)
            return .failure(err)
        }
        accountActionState = .working
        let res = await accountRemote.deleteAccount(accessToken: valid.accessToken, confirmation: confirmationText)
        switch res {
        case .success(let deleted):
            await performLocalSignOut(valid)
            try? await cache?.wipeAccountScopedData()
            await clearMediaCaches()
            resetState(activeUserID: nil)
            accountActionState = .deleted(deleted)
            return .success(deleted)
        case .failure(let appError):
            accountActionState = .failed(appError)
            return .failure(appError)
        }
    }

    private func clearMediaCaches() async {
        await mediaImageCache.clearAll()
        URLCache.shared.removeAllCachedResponses()
        onAccountMediaReset?()
    }

    private func resetState(activeUserID: String?) {
        self.activeUserID = activeUserID
        profile = nil
        draft = nil
        isLoading = false
        staleBanner = nil
        loadError = nil
        saveState = .idle
    }

    private func validSession(_ session: StoredAuthSession?) -> StoredAuthSession? {
        guard let session, !session.isExpired(nowEpochSec: clock().timeIntervalSince1970) else { return nil }
        return session
    }
}
