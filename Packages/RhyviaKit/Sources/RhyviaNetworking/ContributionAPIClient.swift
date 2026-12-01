import Foundation
import RhyviaCore

public protocol ContributionRemoteDataSource: Sendable {
    func confirmCabinetWorking(
        accessToken: String,
        cabinetID: String
    ) async -> Result<CabinetConfirmationResult, AppError>

    func submitProblemReport(
        accessToken: String,
        reporterID: String,
        draft: ProblemReportDraft
    ) async -> Result<ProblemReportRecord, AppError>

    func fetchMyProblemReports(
        accessToken: String,
        reporterID: String,
        limit: Int
    ) async -> Result<[ProblemReportRecord], AppError>

    func submitVenueChangeRequest(
        accessToken: String,
        submittedBy: String,
        draft: VenueChangeRequestDraft
    ) async -> Result<VenueChangeRequestRecord, AppError>

    func fetchMyVenueChangeRequests(
        accessToken: String,
        submittedBy: String,
        limit: Int
    ) async -> Result<[VenueChangeRequestRecord], AppError>
}

private struct ConfirmCabinetRPCBody: Encodable {
    let cabinetID: String

    enum CodingKeys: String, CodingKey {
        case cabinetID = "p_cabinet_id"
    }
}

private struct ProblemReportInsertBody: Encodable {
    let venueID: String
    let cabinetID: String?
    let reporterID: String
    let category: String
    let severity: String
    let title: String
    let description: String
    let clientRequestID: String

    enum CodingKeys: String, CodingKey {
        case venueID = "venue_id"
        case cabinetID = "cabinet_id"
        case reporterID = "reporter_id"
        case category
        case severity
        case title
        case description
        case clientRequestID = "client_request_id"
    }
}

private struct VenueChangeInsertBody: Encodable {
    let requestType: String
    let venueID: String?
    let submittedBy: String
    let reason: String
    let payload: VenueChangePayload
    let clientRequestID: String

    enum CodingKeys: String, CodingKey {
        case requestType = "request_type"
        case venueID = "venue_id"
        case submittedBy = "submitted_by"
        case reason
        case payload
        case clientRequestID = "client_request_id"
    }
}

public struct ContributionAPIClient: ContributionRemoteDataSource {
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

    public func confirmCabinetWorking(
        accessToken: String,
        cabinetID: String
    ) async -> Result<CabinetConfirmationResult, AppError> {
        guard let url = environment.supabaseRPCURL("confirm_cabinet_working") else {
            return .failure(unconfiguredError())
        }
        guard UUIDValidator.isValid(cabinetID) else {
            return .failure(AppError(code: .validationError, message: "Invalid cabinet ID."))
        }
        let body = ConfirmCabinetRPCBody(cabinetID: cabinetID.trimmingCharacters(in: .whitespacesAndNewlines))
        guard let encoded = try? JSONEncoder().encode(body) else {
            return .failure(AppError(code: .internalError, message: "Failed to encode request."))
        }
        let request = makeRequest(url: url, method: "POST", accessToken: accessToken, body: encoded)
        return await execute(request: request, label: "cabinet confirmation") { data in
            let text = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"")) ?? ""
            return .success(CabinetConfirmationResult(cabinetID: body.cabinetID, confirmedAt: text))
        }
    }

    public func submitProblemReport(
        accessToken: String,
        reporterID: String,
        draft: ProblemReportDraft
    ) async -> Result<ProblemReportRecord, AppError> {
        guard let url = environment.supabaseRestTableURL("problem_reports") else {
            return .failure(unconfiguredError())
        }
        if let err = draft.validate() {
            return .failure(AppError(code: .validationError, message: err))
        }
        let payload = ProblemReportInsertBody(
            venueID: draft.venueID.trimmingCharacters(in: .whitespacesAndNewlines),
            cabinetID: draft.cabinetID?.trimmingCharacters(in: .whitespacesAndNewlines),
            reporterID: reporterID.trimmingCharacters(in: .whitespacesAndNewlines),
            category: draft.category.rawValue,
            severity: draft.severity.rawValue,
            title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
            description: draft.description.trimmingCharacters(in: .whitespacesAndNewlines),
            clientRequestID: draft.clientRequestID.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        guard let encoded = try? JSONEncoder().encode(payload) else {
            return .failure(AppError(code: .internalError, message: "Failed to encode problem report."))
        }
        var request = makeRequest(url: url, method: "POST", accessToken: accessToken, body: encoded)
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        return await execute(request: request, label: "problem report") { data in
            decodeFirst(ProblemReportRecord.self, from: data, label: "problem report")
        }
    }

    public func fetchMyProblemReports(
        accessToken: String,
        reporterID: String,
        limit: Int = 25
    ) async -> Result<[ProblemReportRecord], AppError> {
        guard let baseURL = environment.supabaseRestTableURL("problem_reports"),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return .failure(unconfiguredError())
        }
        let clamped = min(max(limit, 1), 50)
        let cleanReporter = reporterID.trimmingCharacters(in: .whitespacesAndNewlines)
        components.queryItems = [
            URLQueryItem(name: "reporter_id", value: "eq.\(cleanReporter)"),
            URLQueryItem(name: "order", value: "created_at.desc"),
            URLQueryItem(name: "limit", value: String(clamped)),
        ]
        guard let url = components.url else { return .failure(unconfiguredError()) }
        let request = makeRequest(url: url, method: "GET", accessToken: accessToken, body: nil)
        return await execute(request: request, label: "problem reports") { data in
            decodeList(ProblemReportRecord.self, from: data, label: "problem reports")
        }
    }

    public func submitVenueChangeRequest(
        accessToken: String,
        submittedBy: String,
        draft: VenueChangeRequestDraft
    ) async -> Result<VenueChangeRequestRecord, AppError> {
        guard let url = environment.supabaseRestTableURL("venue_change_requests") else {
            return .failure(unconfiguredError())
        }
        if let err = draft.validate() {
            return .failure(AppError(code: .validationError, message: err))
        }
        let payload = VenueChangeInsertBody(
            requestType: draft.requestType.rawValue,
            venueID: draft.venueID?.trimmingCharacters(in: .whitespacesAndNewlines),
            submittedBy: submittedBy.trimmingCharacters(in: .whitespacesAndNewlines),
            reason: draft.reason.trimmingCharacters(in: .whitespacesAndNewlines),
            payload: draft.payload.normalized(),
            clientRequestID: draft.clientRequestID.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        guard let encoded = try? JSONEncoder().encode(payload) else {
            return .failure(AppError(code: .internalError, message: "Failed to encode venue change request."))
        }
        var request = makeRequest(url: url, method: "POST", accessToken: accessToken, body: encoded)
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        return await execute(request: request, label: "venue change request") { data in
            decodeFirst(VenueChangeRequestRecord.self, from: data, label: "venue change request")
        }
    }

    public func fetchMyVenueChangeRequests(
        accessToken: String,
        submittedBy: String,
        limit: Int = 25
    ) async -> Result<[VenueChangeRequestRecord], AppError> {
        guard let baseURL = environment.supabaseRestTableURL("venue_change_requests"),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return .failure(unconfiguredError())
        }
        let clamped = min(max(limit, 1), 50)
        components.queryItems = [
            URLQueryItem(
                name: "submitted_by",
                value: "eq.\(submittedBy.trimmingCharacters(in: .whitespacesAndNewlines))"
            ),
            URLQueryItem(name: "order", value: "created_at.desc"),
            URLQueryItem(name: "limit", value: String(clamped)),
        ]
        guard let url = components.url else { return .failure(unconfiguredError()) }
        let request = makeRequest(url: url, method: "GET", accessToken: accessToken, body: nil)
        return await execute(request: request, label: "venue change requests") { data in
            decodeList(VenueChangeRequestRecord.self, from: data, label: "venue change requests")
        }
    }

    private func makeRequest(url: URL, method: String, accessToken: String, body: Data?) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 15
        request.setValue(environment.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ios", forHTTPHeaderField: "X-Rhyvia-Platform")
        request.setValue(appVersion, forHTTPHeaderField: "X-Rhyvia-App-Version")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        return request
    }

    private func execute<T>(
        request: URLRequest,
        label: String,
        decode: (Data) -> Result<T, AppError>
    ) async -> Result<T, AppError> {
        do {
            let (data, response) = try await loader.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failure(AppError(code: .unavailable, message: "Unexpected non-HTTP response.", retryable: true))
            }
            guard (200..<300).contains(http.statusCode) else {
                return .failure(
                    SupabaseErrorMapper.mapError(httpStatus: http.statusCode, data: data, fallbackLabel: label)
                )
            }
            return decode(data)
        } catch {
            return .failure(
                AppError(
                    code: .unavailable,
                    message: error.localizedDescription,
                    retryable: true
                )
            )
        }
    }

    private func decodeFirst<T: Decodable>(_ type: T.Type, from data: Data, label: String) -> Result<T, AppError> {
        guard let list = try? JSONDecoder().decode([T].self, from: data),
              let first = list.first else {
            return .failure(AppError(code: .unavailable, message: "Malformed \(label) response."))
        }
        return .success(first)
    }

    private func decodeList<T: Decodable>(_ type: T.Type, from data: Data, label: String) -> Result<[T], AppError> {
        guard let list = try? JSONDecoder().decode([T].self, from: data) else {
            return .failure(AppError(code: .unavailable, message: "Malformed \(label) response."))
        }
        return .success(list)
    }

    private func unconfiguredError() -> AppError {
        AppError(code: .unavailable, message: "Supabase backend is not configured in this build.", retryable: false)
    }
}
