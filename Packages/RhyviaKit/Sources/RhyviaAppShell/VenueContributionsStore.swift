import Foundation
import Observation
import RhyviaAuth
import RhyviaCore
import RhyviaNetworking

public enum CabinetConfirmState: Equatable, Sendable {
    case idle
    case submitting
    case confirmed(confirmedAt: String)
    case failed(AppError)
}

public enum SubmissionState<T: Equatable & Sendable>: Equatable, Sendable {
    case idle
    case submitting
    case succeeded(record: T?, idempotentDuplicate: Bool)
    case failed(AppError)
}

@MainActor
@Observable
public final class VenueContributionsStore {
    public private(set) var activeUserID: String?
    public private(set) var cabinetConfirmStates: [String: CabinetConfirmState] = [:]
    public var problemReportDraft: ProblemReportDraft?
    public private(set) var problemReportState: SubmissionState<ProblemReportRecord> = .idle
    public var venueChangeDraft: VenueChangeRequestDraft?
    public private(set) var venueChangeState: SubmissionState<VenueChangeRequestRecord> = .idle
    public private(set) var myProblemReports: [ProblemReportRecord] = []
    public private(set) var myVenueChangeRequests: [VenueChangeRequestRecord] = []
    public private(set) var isLoadingHistory = false
    public private(set) var historyError: AppError?

    private let remote: any ContributionRemoteDataSource
    private let clock: @Sendable () -> TimeInterval
    private var sessionGeneration: UInt64 = 0

    public init(
        remote: any ContributionRemoteDataSource,
        clock: @escaping @Sendable () -> TimeInterval = { Date().timeIntervalSince1970 }
    ) {
        self.remote = remote
        self.clock = clock
    }

    public func syncSession(_ session: StoredAuthSession?) {
        let validUID = validSession(session)?.userID
        if let previousUID = activeUserID, validUID != previousUID {
            sessionGeneration &+= 1
            activeUserID = validUID
            cabinetConfirmStates = [:]
            problemReportDraft = nil
            problemReportState = .idle
            venueChangeDraft = nil
            venueChangeState = .idle
            myProblemReports = []
            myVenueChangeRequests = []
            isLoadingHistory = false
            historyError = nil
        } else if activeUserID == nil, let validUID {
            sessionGeneration &+= 1
            activeUserID = validUID
        }
    }

    @discardableResult
    public func confirmCabinetWorking(
        session: StoredAuthSession?,
        cabinetID: String
    ) async -> Result<CabinetConfirmationResult, AppError> {
        syncSession(session)
        guard let valid = validSession(session) else {
            let err = AppError(code: .unauthenticated, message: "Sign in to confirm cabinet status.")
            cabinetConfirmStates[cabinetID] = .failed(err)
            return .failure(err)
        }
        if case .submitting = cabinetConfirmStates[cabinetID] {
            return .failure(AppError(code: .conflict, message: "Confirmation already in progress."))
        }
        cabinetConfirmStates[cabinetID] = .submitting
        let outcome = await remote.confirmCabinetWorking(accessToken: valid.accessToken, cabinetID: cabinetID)
        switch outcome {
        case .success(let confirmed):
            cabinetConfirmStates[cabinetID] = .confirmed(confirmedAt: confirmed.confirmedAt)
        case .failure(let error):
            cabinetConfirmStates[cabinetID] = .failed(error)
        }
        return outcome
    }

    public func startProblemReportDraft(venueID: String, cabinetID: String? = nil) {
        problemReportDraft = ProblemReportDraft(
            clientRequestID: UUIDValidator.newID(),
            venueID: venueID,
            cabinetID: cabinetID
        )
        problemReportState = .idle
    }

    @discardableResult
    public func submitProblemReport(session: StoredAuthSession?) async -> Result<ProblemReportRecord?, AppError> {
        syncSession(session)
        guard let draft = problemReportDraft else {
            let err = AppError(code: .validationError, message: "No report draft active.")
            problemReportState = .failed(err)
            return .failure(err)
        }
        guard let valid = validSession(session) else {
            let err = AppError(code: .unauthenticated, message: "Sign in to submit a report.")
            problemReportState = .failed(err)
            return .failure(err)
        }
        if let validationError = draft.validate() {
            let err = AppError(code: .validationError, message: validationError)
            problemReportState = .failed(err)
            return .failure(err)
        }
        if case .submitting = problemReportState {
            return .failure(AppError(code: .conflict, message: "Submission already in progress."))
        }
        problemReportState = .submitting
        let outcome = await remote.submitProblemReport(
            accessToken: valid.accessToken,
            reporterID: valid.userID,
            draft: draft
        )
        switch outcome {
        case .success(let record):
            problemReportState = .succeeded(record: record, idempotentDuplicate: false)
            myProblemReports = [record] + myProblemReports.filter { $0.id != record.id }
            return .success(record)
        case .failure(let error):
            if error.code == .conflict {
                problemReportState = .succeeded(record: nil, idempotentDuplicate: true)
                return .success(nil)
            }
            problemReportState = .failed(error)
            return .failure(error)
        }
    }

    public func startVenueChangeDraft(_ draft: VenueChangeRequestDraft) {
        venueChangeDraft = draft
        venueChangeState = .idle
    }

    @discardableResult
    public func submitVenueChangeRequest(
        session: StoredAuthSession?
    ) async -> Result<VenueChangeRequestRecord?, AppError> {
        syncSession(session)
        guard let draft = venueChangeDraft else {
            let err = AppError(code: .validationError, message: "No venue change draft active.")
            venueChangeState = .failed(err)
            return .failure(err)
        }
        guard let valid = validSession(session) else {
            let err = AppError(code: .unauthenticated, message: "Sign in to submit venue edits.")
            venueChangeState = .failed(err)
            return .failure(err)
        }
        if let validationError = draft.validate() {
            let err = AppError(code: .validationError, message: validationError)
            venueChangeState = .failed(err)
            return .failure(err)
        }
        if case .submitting = venueChangeState {
            return .failure(AppError(code: .conflict, message: "Submission already in progress."))
        }
        venueChangeState = .submitting
        let outcome = await remote.submitVenueChangeRequest(
            accessToken: valid.accessToken,
            submittedBy: valid.userID,
            draft: draft
        )
        switch outcome {
        case .success(let record):
            venueChangeState = .succeeded(record: record, idempotentDuplicate: false)
            myVenueChangeRequests = [record] + myVenueChangeRequests.filter { $0.id != record.id }
            return .success(record)
        case .failure(let error):
            if error.code == .conflict {
                venueChangeState = .succeeded(record: nil, idempotentDuplicate: true)
                return .success(nil)
            }
            venueChangeState = .failed(error)
            return .failure(error)
        }
    }

    public func loadContributionHistory(session: StoredAuthSession?) async {
        syncSession(session)
        guard let valid = validSession(session) else {
            historyError = AppError(code: .unauthenticated, message: "Sign in to view contributions.")
            isLoadingHistory = false
            return
        }
        let generation = sessionGeneration
        isLoadingHistory = true
        historyError = nil
        let reportsOutcome = await remote.fetchMyProblemReports(
            accessToken: valid.accessToken,
            reporterID: valid.userID,
            limit: 25
        )
        let changesOutcome = await remote.fetchMyVenueChangeRequests(
            accessToken: valid.accessToken,
            submittedBy: valid.userID,
            limit: 25
        )
        guard sessionGeneration == generation else { return }
        if case .success(let reports) = reportsOutcome {
            myProblemReports = reports
        }
        if case .success(let changes) = changesOutcome {
            myVenueChangeRequests = changes
        }
        if case .failure(let err) = reportsOutcome {
            historyError = err
        } else if case .failure(let err) = changesOutcome {
            historyError = err
        }
        isLoadingHistory = false
    }

    private func validSession(_ session: StoredAuthSession?) -> StoredAuthSession? {
        guard let session, !session.isExpired(nowEpochSec: clock()) else { return nil }
        return session
    }
}
