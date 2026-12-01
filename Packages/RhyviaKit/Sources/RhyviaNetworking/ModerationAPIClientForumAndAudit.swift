import Foundation
import RhyviaCore

public extension ModerationAPIClient {
    func fetchOpenContentFlags(
        accessToken: String,
        limit: Int = 50
    ) async -> Result<[ModerationContentFlagItem], AppError> {
        guard let baseURL = environment.supabaseRestTableURL("content_flags") else { return unconfiguredFailure() }
        let query = [
            URLQueryItem(name: "select", value: Self.contentFlagSelect),
            URLQueryItem(name: "status", value: "eq.open"),
            URLQueryItem(name: "order", value: "created_at.asc"),
            URLQueryItem(name: "limit", value: String(min(max(limit, 1), 50)))
        ]
        guard let url = buildURL(baseURL, queryItems: query) else { return invalidURLFailure() }
        let req = makeAuthRequest(url: url, method: "GET", accessToken: accessToken)
        return await execute(req, fallback: "content flags") { data in
            guard let rows = try? JSONDecoder().decode([ModContentFlagDTO].self, from: data) else {
                return .failure(AppError(code: .unavailable, message: "Malformed content flags response."))
            }
            return .success(rows.map { $0.toDomain() })
        }
    }

    func resolveContentFlag(
        accessToken: String,
        flagID: String,
        status: ContentFlagStatus,
        hideTarget: Bool = false
    ) async -> Result<Void, AppError> {
        guard UUIDValidator.isValid(flagID) else {
            return .failure(AppError(code: .validationError, message: "Invalid flag ID.", retryable: false))
        }
        if let err = ModerationTransitionValidator.validateContentFlagTransition(
            currentStatus: "open",
            targetStatus: status.rawValue
        ) {
            return .failure(AppError(code: .validationError, message: err, retryable: false))
        }
        guard let url = environment.supabaseRPCURL("mod_resolve_content_flag") else { return unconfiguredFailure() }
        let payload = ModResolveFlagPayload(flagID: flagID, status: status.rawValue, hideTarget: hideTarget)
        let req = makeAuthRequest(url: url, method: "POST", accessToken: accessToken, body: payload)
        return await execute(req, fallback: "resolve abuse report") { _ in .success(()) }
    }

    func moderateForumThread(
        accessToken: String,
        threadID: String,
        patch: ForumThreadModerationPatch
    ) async -> Result<ForumThreadModerationResult, AppError> {
        guard UUIDValidator.isValid(threadID), patch.hasChanges else {
            return .failure(AppError(code: .validationError, message: "Invalid thread moderation patch."))
        }
        guard let baseURL = environment.supabaseRestTableURL("forum_threads") else { return unconfiguredFailure() }
        let query = [
            URLQueryItem(name: "id", value: "eq.\(threadID)"),
            URLQueryItem(name: "select", value: "id,is_pinned,is_locked,is_hidden")
        ]
        guard let url = buildURL(baseURL, queryItems: query) else { return invalidURLFailure() }
        let payload = ThreadModerationPatchPayload(
            isPinned: patch.isPinned,
            isLocked: patch.isLocked,
            isHidden: patch.isHidden
        )
        var req = makeAuthRequest(url: url, method: "PATCH", accessToken: accessToken, body: payload)
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")
        return await execute(req, fallback: "moderate thread") { data in
            guard let row = (try? JSONDecoder().decode([ForumThreadStateDTO].self, from: data))?.first else {
                return .failure(AppError(code: .forbidden, message: "Moderator permissions are required."))
            }
            return .success(
                ForumThreadModerationResult(
                    id: row.id,
                    isPinned: row.isPinned,
                    isLocked: row.isLocked,
                    isHidden: row.isHidden
                )
            )
        }
    }

    func moderateForumPost(
        accessToken: String,
        postID: String,
        isHidden: Bool
    ) async -> Result<ForumPostModerationResult, AppError> {
        guard UUIDValidator.isValid(postID) else {
            return .failure(AppError(code: .validationError, message: "Invalid post ID.", retryable: false))
        }
        guard let baseURL = environment.supabaseRestTableURL("forum_posts") else { return unconfiguredFailure() }
        let query = [
            URLQueryItem(name: "id", value: "eq.\(postID)"),
            URLQueryItem(name: "select", value: "id,is_hidden")
        ]
        guard let url = buildURL(baseURL, queryItems: query) else { return invalidURLFailure() }
        var req = makeAuthRequest(
            url: url,
            method: "PATCH",
            accessToken: accessToken,
            body: PostModerationPatchPayload(isHidden: isHidden)
        )
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")
        return await execute(req, fallback: "moderate reply") { data in
            guard let row = (try? JSONDecoder().decode([ForumPostStateDTO].self, from: data))?.first else {
                return .failure(AppError(code: .forbidden, message: "Moderator permissions are required."))
            }
            return .success(ForumPostModerationResult(id: row.id, isHidden: row.isHidden))
        }
    }

    func fetchModerationAuditHistory(
        accessToken: String,
        limit: Int = 25
    ) async -> Result<[ModerationAuditEntry], AppError> {
        guard let revBase = environment.supabaseRestTableURL("venue_revisions"),
              let flagBase = environment.supabaseRestTableURL("content_flags") else {
            return unconfiguredFailure()
        }
        let clamped = min(max(limit, 1), 30)
        let revQuery = [
            URLQueryItem(
                name: "select",
                value: "id,action,summary,created_at,approver:profiles!venue_revisions_approved_by_fkey(username)"
            ),
            URLQueryItem(name: "order", value: "created_at.desc"),
            URLQueryItem(name: "limit", value: String(clamped))
        ]
        let flagQuery = [
            URLQueryItem(
                name: "select",
                value: "id,target_type,status,resolved_at,created_at,"
                    + "resolver:profiles!content_flags_resolved_by_fkey(username)"
            ),
            URLQueryItem(name: "status", value: "in.(resolved,dismissed)"),
            URLQueryItem(name: "order", value: "resolved_at.desc.nullslast"),
            URLQueryItem(name: "limit", value: String(clamped))
        ]
        guard let revURL = buildURL(revBase, queryItems: revQuery),
              let flagURL = buildURL(flagBase, queryItems: flagQuery) else {
            return invalidURLFailure()
        }
        let revRes: Result<[ModerationAuditEntry], AppError> = await execute(
            makeAuthRequest(url: revURL, method: "GET", accessToken: accessToken),
            fallback: "audit history"
        ) { data in
            let rows = (try? JSONDecoder().decode([AuditVenueRevisionDTO].self, from: data)) ?? []
            return .success(rows.map { $0.toAuditEntry() })
        }
        guard case .success(let revEntries) = revRes else { return revRes }
        let flagRes: Result<[ModerationAuditEntry], AppError> = await execute(
            makeAuthRequest(url: flagURL, method: "GET", accessToken: accessToken),
            fallback: "audit history"
        ) { data in
            let rows = (try? JSONDecoder().decode([AuditFlagResolutionDTO].self, from: data)) ?? []
            return .success(rows.map { $0.toAuditEntry() })
        }
        guard case .success(let flagEntries) = flagRes else { return flagRes }
        let merged = (revEntries + flagEntries).sorted { $0.occurredAt > $1.occurredAt }
        return .success(Array(merged.prefix(clamped)))
    }
}

extension ModerationAPIClient {
    func buildURL(_ base: URL, queryItems: [URLQueryItem]) -> URL? {
        var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
        comps?.queryItems = queryItems
        return comps?.url
    }

    func makeAuthRequest(url: URL, method: String, accessToken: String) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 15
        req.setValue(environment.supabaseAnonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("ios", forHTTPHeaderField: "X-Rhyvia-Platform")
        req.setValue(appVersion, forHTTPHeaderField: "X-Rhyvia-App-Version")
        return req
    }

    func makeAuthRequest<Body: Encodable>(
        url: URL,
        method: String,
        accessToken: String,
        body: Body
    ) -> URLRequest {
        var req = makeAuthRequest(url: url, method: method, accessToken: accessToken)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONEncoder().encode(body)
        return req
    }

    func execute<T>(
        _ req: URLRequest,
        fallback: String,
        parse: (Data) -> Result<T, AppError>
    ) async -> Result<T, AppError> {
        do {
            let (data, response) = try await loader.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                return .failure(AppError(code: .unavailable, message: "Network unavailable.", retryable: true))
            }
            if (200...299).contains(http.statusCode) { return parse(data) }
            let mapped = SupabaseErrorMapper.mapError(httpStatus: http.statusCode, data: data, fallbackLabel: fallback)
            return .failure(mapped)
        } catch {
            return .failure(AppError(code: .unavailable, message: "Could not reach RHYVIA servers.", retryable: true))
        }
    }

    func unconfiguredFailure<T>() -> Result<T, AppError> {
        .failure(AppError(code: .unavailable, message: "Supabase backend is not configured.", retryable: false))
    }

    func invalidURLFailure<T>() -> Result<T, AppError> {
        .failure(AppError(code: .validationError, message: "Invalid request URL.", retryable: false))
    }
}
