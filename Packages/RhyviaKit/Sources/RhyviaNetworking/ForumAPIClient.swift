import Foundation
import RhyviaCore

public struct ForumThreadQuery: Equatable, Sendable {
    public let categoryID: String?
    public let searchQuery: String
    public let sort: ForumSortOption
    public let limit: Int
    public let offset: Int

    public init(
        categoryID: String? = nil,
        searchQuery: String = "",
        sort: ForumSortOption = .latest,
        limit: Int = 20,
        offset: Int = 0
    ) {
        self.categoryID = categoryID
        self.searchQuery = searchQuery
        self.sort = sort
        self.limit = limit
        self.offset = offset
    }
}

public protocol ForumRemoteDataSource: Sendable {
    func fetchCategories() async -> Result<[ForumCategory], AppError>
    func fetchThreads(query: ForumThreadQuery, accessToken: String?) async -> Result<[ForumThreadSummary], AppError>
    func fetchThreadByID(_ threadID: String, accessToken: String?) async -> Result<ForumThreadSummary, AppError>
    func fetchThreadPosts(
        threadID: String,
        limit: Int,
        offset: Int,
        accessToken: String?
    ) async -> Result<[ForumPostItem], AppError>
    func createThread(
        accessToken: String,
        authorID: String,
        draft: ForumThreadDraft
    ) async -> Result<ForumThreadSummary, AppError>
    func createReply(
        accessToken: String,
        authorID: String,
        draft: ForumReplyDraft
    ) async -> Result<ForumPostItem, AppError>
}

public struct ForumAPIClient: ForumRemoteDataSource, Sendable {
    private static let publicProfilesRPC = "get_public_profiles"
    private static let publicProfileBatchLimit = 100
    private static let threadSelect =
        "id,category_id,venue_id,game_id,author_id,title,body,is_pinned,is_locked,is_hidden," +
        "reply_count,last_activity_at,created_at,updated_at," +
        "forum_categories(id,slug,name)"
    private static let postSelect =
        "id,thread_id,parent_id,author_id,body,is_hidden,created_at,updated_at"

    private let loader: any HTTPDataLoader
    private let environment: RhyviaEnvironment
    private let appVersion: String

    public init(
        loader: any HTTPDataLoader = URLSession.shared,
        environment: RhyviaEnvironment,
        appVersion: String
    ) {
        self.loader = loader
        self.environment = environment
        self.appVersion = appVersion
    }

    public func fetchCategories() async -> Result<[ForumCategory], AppError> {
        guard let baseURL = environment.supabaseRestTableURL("forum_categories") else {
            return .success(CanonicalForumCategories.defaultCategories)
        }
        let items = [
            URLQueryItem(name: "select", value: "id,slug,name,description,sort_order"),
            URLQueryItem(name: "order", value: "sort_order.asc,name.asc")
        ]
        guard let url = buildURL(baseURL, queryItems: items) else { return invalidURLFailure() }
        var req = URLRequest(url: url)
        applyHeaders(&req, accessToken: nil)
        return await execute(req, fallback: "forum categories") { data in
            let parsed = (try? JSONDecoder().decode([ForumCategory].self, from: data)) ?? []
            return .success(parsed.isEmpty ? CanonicalForumCategories.defaultCategories : parsed)
        }
    }

    public func fetchThreads(
        query: ForumThreadQuery,
        accessToken: String? = nil
    ) async -> Result<[ForumThreadSummary], AppError> {
        guard let baseURL = environment.supabaseRestTableURL("forum_threads") else { return unconfiguredFailure() }
        var items = [
            URLQueryItem(name: "select", value: Self.threadSelect),
            URLQueryItem(name: "order", value: query.sort.orderClause),
            URLQueryItem(name: "limit", value: String(min(50, max(1, query.limit)))),
            URLQueryItem(name: "offset", value: String(max(0, query.offset)))
        ]
        if let categoryID = query.categoryID, UUIDValidator.isValid(categoryID) {
            items.append(URLQueryItem(name: "category_id", value: "eq.\(categoryID)"))
        }
        let escaped = ForumSearchQuerySanitizer.escapeIlike(query.searchQuery)
        if !escaped.isEmpty {
            items.append(URLQueryItem(name: "title", value: "ilike.*\(escaped)*"))
        }
        guard let url = buildURL(baseURL, queryItems: items) else { return invalidURLFailure() }
        var req = URLRequest(url: url)
        applyHeaders(&req, accessToken: accessToken)
        let rowsResult: Result<[ForumThreadRowDTO], AppError> = await execute(req, fallback: "forum threads") { data in
            guard let rows = try? JSONDecoder().decode([ForumThreadRowDTO].self, from: data) else {
                return .failure(AppError(code: .internalError, message: "Malformed forum response.", retryable: false))
            }
            return .success(rows)
        }
        switch rowsResult {
        case .success(let rows):
            let lookup = await fetchPublicProfiles(authorIDs: rows.compactMap(\.authorID), accessToken: accessToken)
            return .success(rows.map { $0.toDomain(lookup: lookup) })
        case .failure(let err):
            return .failure(err)
        }
    }

    public func fetchThreadByID(
        _ threadID: String,
        accessToken: String? = nil
    ) async -> Result<ForumThreadSummary, AppError> {
        guard UUIDValidator.isValid(threadID) else { return validationFailure("Invalid thread ID.") }
        guard let baseURL = environment.supabaseRestTableURL("forum_threads") else { return unconfiguredFailure() }
        let items = [
            URLQueryItem(name: "select", value: Self.threadSelect),
            URLQueryItem(name: "id", value: "eq.\(threadID)"),
            URLQueryItem(name: "limit", value: "1")
        ]
        guard let url = buildURL(baseURL, queryItems: items) else { return invalidURLFailure() }
        var req = URLRequest(url: url)
        applyHeaders(&req, accessToken: accessToken)
        let rowResult: Result<ForumThreadRowDTO, AppError> = await execute(req, fallback: "forum thread") { data in
            guard let rows = try? JSONDecoder().decode([ForumThreadRowDTO].self, from: data) else {
                return .failure(AppError(code: .internalError, message: "Malformed thread response.", retryable: false))
            }
            if let first = rows.first {
                return .success(first)
            }
            return .failure(
                AppError(
                    code: .notFound,
                    message: "This discussion thread is unavailable or was removed.",
                    retryable: false
                )
            )
        }
        switch rowResult {
        case .success(let row):
            let lookup = await fetchPublicProfiles(
                authorIDs: row.authorID.map { [$0] } ?? [],
                accessToken: accessToken
            )
            return .success(row.toDomain(lookup: lookup))
        case .failure(let err):
            return .failure(err)
        }
    }

    public func fetchThreadPosts(
        threadID: String,
        limit: Int = 50,
        offset: Int = 0,
        accessToken: String? = nil
    ) async -> Result<[ForumPostItem], AppError> {
        guard UUIDValidator.isValid(threadID) else { return validationFailure("Invalid thread ID.") }
        guard let baseURL = environment.supabaseRestTableURL("forum_posts") else { return unconfiguredFailure() }
        let items = [
            URLQueryItem(name: "select", value: Self.postSelect),
            URLQueryItem(name: "thread_id", value: "eq.\(threadID)"),
            URLQueryItem(name: "order", value: "created_at.asc"),
            URLQueryItem(name: "limit", value: String(min(100, max(1, limit)))),
            URLQueryItem(name: "offset", value: String(max(0, offset)))
        ]
        guard let url = buildURL(baseURL, queryItems: items) else { return invalidURLFailure() }
        var req = URLRequest(url: url)
        applyHeaders(&req, accessToken: accessToken)
        let rowsResult: Result<[ForumPostRowDTO], AppError> = await execute(req, fallback: "forum replies") { data in
            guard let rows = try? JSONDecoder().decode([ForumPostRowDTO].self, from: data) else {
                let err = AppError(code: .internalError, message: "Malformed replies response.", retryable: false)
                return .failure(err)
            }
            return .success(rows)
        }
        switch rowsResult {
        case .success(let rows):
            let lookup = await fetchPublicProfiles(authorIDs: rows.compactMap(\.authorID), accessToken: accessToken)
            return .success(rows.map { $0.toDomain(lookup: lookup) })
        case .failure(let err):
            return .failure(err)
        }
    }

    public func createThread(
        accessToken: String,
        authorID: String,
        draft: ForumThreadDraft
    ) async -> Result<ForumThreadSummary, AppError> {
        if let err = draft.validate() { return validationFailure(err) }
        guard UUIDValidator.isValid(authorID) else { return validationFailure("Invalid author ID.") }
        guard let baseURL = environment.supabaseRestTableURL("forum_threads"),
              let url = buildURL(baseURL, queryItems: [URLQueryItem(name: "select", value: Self.threadSelect)]) else {
            return unconfiguredFailure()
        }
        let payload = CreateThreadPayload(
            categoryID: draft.categoryID,
            venueID: draft.venueID,
            gameID: draft.gameID,
            authorID: authorID,
            title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
            body: draft.body.trimmingCharacters(in: .whitespacesAndNewlines),
            clientRequestID: draft.clientRequestID
        )
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        applyHeaders(&req, accessToken: accessToken)
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONEncoder().encode(payload)
        let createdResult: Result<ForumThreadRowDTO, AppError> = await execute(req, fallback: "create thread") { data in
            if let created = (try? JSONDecoder().decode([ForumThreadRowDTO].self, from: data))?.first {
                return .success(created)
            }
            return .failure(AppError(code: .internalError, message: "Empty response creating thread.", retryable: true))
        }
        switch createdResult {
        case .success(let created):
            let lookup = await fetchPublicProfiles(
                authorIDs: created.authorID.map { [$0] } ?? [],
                accessToken: accessToken
            )
            return .success(created.toDomain(lookup: lookup))
        case .failure(let err):
            return .failure(err)
        }
    }

    public func createReply(
        accessToken: String,
        authorID: String,
        draft: ForumReplyDraft
    ) async -> Result<ForumPostItem, AppError> {
        if let err = draft.validate() { return validationFailure(err) }
        guard UUIDValidator.isValid(authorID) else { return validationFailure("Invalid author ID.") }
        guard let baseURL = environment.supabaseRestTableURL("forum_posts"),
              let url = buildURL(baseURL, queryItems: [URLQueryItem(name: "select", value: Self.postSelect)]) else {
            return unconfiguredFailure()
        }
        let payload = CreateReplyPayload(
            threadID: draft.threadID,
            parentID: draft.parentID,
            authorID: authorID,
            body: draft.body.trimmingCharacters(in: .whitespacesAndNewlines),
            clientRequestID: draft.clientRequestID
        )
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        applyHeaders(&req, accessToken: accessToken)
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONEncoder().encode(payload)
        let createdResult: Result<ForumPostRowDTO, AppError> = await execute(req, fallback: "create reply") { data in
            if let created = (try? JSONDecoder().decode([ForumPostRowDTO].self, from: data))?.first {
                return .success(created)
            }
            return .failure(AppError(code: .internalError, message: "Empty response posting reply.", retryable: true))
        }
        switch createdResult {
        case .success(let created):
            let lookup = await fetchPublicProfiles(
                authorIDs: created.authorID.map { [$0] } ?? [],
                accessToken: accessToken
            )
            return .success(created.toDomain(lookup: lookup))
        case .failure(let err):
            return .failure(err)
        }
    }
}

private extension ForumAPIClient {
    func fetchPublicProfiles(authorIDs: [String], accessToken: String?) async -> PublicProfileLookupResult {
        var seen: Set<String> = []
        var uniqueIDs: [String] = []
        for raw in authorIDs {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if UUIDValidator.isValid(clean), seen.insert(clean).inserted {
                uniqueIDs.append(clean)
            }
        }
        guard !uniqueIDs.isEmpty else {
            return PublicProfileLookupResult(profilesByID: [:], succeeded: true)
        }
        guard let rpcURL = environment.supabaseRPCURL(Self.publicProfilesRPC) else {
            return PublicProfileLookupResult(profilesByID: [:], succeeded: false)
        }
        var resolved: [String: ForumAuthorSummary] = [:]
        var allSucceeded = true
        var start = 0
        while start < uniqueIDs.count {
            let end = min(start + Self.publicProfileBatchLimit, uniqueIDs.count)
            let batch = Array(uniqueIDs[start..<end])
            if let rows = await fetchPublicProfileBatch(url: rpcURL, userIDs: batch, accessToken: accessToken) {
                for row in rows {
                    resolved[row.id.lowercased()] = row.toAuthorSummary()
                }
            } else {
                allSucceeded = false
            }
            start = end
        }
        return PublicProfileLookupResult(profilesByID: resolved, succeeded: allSucceeded)
    }

    func fetchPublicProfileBatch(
        url: URL,
        userIDs: [String],
        accessToken: String?
    ) async -> [PublicProfileRowDTO]? {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        applyHeaders(&req, accessToken: accessToken)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONEncoder().encode(PublicProfilesRPCPayload(userIDs: userIDs))
        do {
            let (data, response) = try await loader.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            return try? JSONDecoder().decode([PublicProfileRowDTO].self, from: data)
        } catch {
            return nil
        }
    }

    func buildURL(_ base: URL, queryItems: [URLQueryItem]) -> URL? {
        var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
        comps?.queryItems = queryItems
        return comps?.url
    }

    func applyHeaders(_ req: inout URLRequest, accessToken: String?) {
        let token = (accessToken?.isEmpty == false ? accessToken : nil) ?? environment.supabaseAnonKey
        req.setValue(environment.supabaseAnonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("ios", forHTTPHeaderField: "X-Rhyvia-Platform")
        req.setValue(appVersion, forHTTPHeaderField: "X-Rhyvia-App-Version")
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
            if (200...299).contains(http.statusCode) {
                return parse(data)
            }
            let mapped = SupabaseErrorMapper.mapError(
                httpStatus: http.statusCode,
                data: data,
                fallbackLabel: fallback
            )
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

    func validationFailure<T>(_ message: String) -> Result<T, AppError> {
        .failure(AppError(code: .validationError, message: message, retryable: false))
    }
}
