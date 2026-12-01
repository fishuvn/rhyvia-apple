import Foundation
import Testing
@testable import RhyviaCore

private struct M6GoldenFixture: Decodable {
    let version: String
    let permissionMatrixCases: [M6PermissionCase]
    let abuseReportValidationCases: [M6AbuseValidationCase]
    let queueTransitionCases: [M6QueueTransitionCase]
    let forumModerationTransitionCases: [M6ForumModCase]
}

private struct M6PermissionCase: Decodable {
    let name: String
    let isAuthenticated: Bool
    let role: String?
    let isBanned: Bool
    let isOfflineStale: Bool
    let canWriteCommunity: Bool
    let canSubmitAbuseReport: Bool
    let canAccessModeration: Bool
    let canModerateForum: Bool
    let canReviewQueues: Bool
    let canReadModerationAudit: Bool
}

private struct M6AbuseValidationCase: Decodable {
    let name: String
    let targetType: String
    let targetAvailable: Bool
    let reasonCategory: String
    let detail: String
    let expectedValid: Bool
}

private struct M6QueueTransitionCase: Decodable {
    let name: String
    let queue: String
    let currentStatus: String
    let action: String
    let note: String
    let expectedValid: Bool
    let expectedNextStatus: String?
}

private struct M6ForumModCase: Decodable {
    let name: String
    let targetType: String
    let initialPinned: Bool
    let initialLocked: Bool
    let initialHidden: Bool
    let patchPinned: Bool?
    let patchLocked: Bool?
    let patchHidden: Bool?
    let expectedPinned: Bool
    let expectedLocked: Bool
    let expectedHidden: Bool
}

@Suite("M6 Golden Moderation, Permissions & Safety Rules")
struct M6ModerationGoldenTests {
    private func loadFixture() throws -> M6GoldenFixture {
        let url = try #require(
            Bundle.module.url(
                forResource: "m6-moderation-and-safety-golden.v1",
                withExtension: "json",
                subdirectory: "Fixtures"
            )
        )
        return try JSONDecoder().decode(M6GoldenFixture.self, from: try Data(contentsOf: url))
    }

    @Test("Permission matrix golden fixture enforces role, suspension, and offline-stale rules")
    func permissionMatrixGoldenParity() throws {
        let fixture = try loadFixture()
        #expect(!fixture.permissionMatrixCases.isEmpty)
        for item in fixture.permissionMatrixCases {
            let result = AccountSafetyEvaluator.evaluate(
                isAuthenticated: item.isAuthenticated,
                role: item.role,
                isBanned: item.isBanned,
                isOfflineStale: item.isOfflineStale
            )
            #expect(result.canWriteCommunity == item.canWriteCommunity)
            #expect(result.canSubmitAbuseReport == item.canSubmitAbuseReport)
            #expect(result.canAccessModeration == item.canAccessModeration)
            #expect(result.canModerateForum == item.canModerateForum)
            #expect(result.canReviewQueues == item.canReviewQueues)
            #expect(result.canReadModerationAudit == item.canReadModerationAudit)
        }
    }

    @Test("Abuse report validation and queue transitions match shared M6 golden fixture")
    func abuseAndTransitionGoldenParity() throws {
        let fixture = try loadFixture()
        for item in fixture.abuseReportValidationCases {
            let targetType: AbuseReportTargetType = item.targetType == "thread" ? .thread : .post
            let draft = AbuseReportDraft(
                targetType: targetType,
                targetID: "11111111-1111-4111-8111-111111111111",
                targetAvailable: item.targetAvailable,
                reasonCategory: AbuseReportReasonCategory.fromAPIValue(item.reasonCategory),
                detail: item.detail
            )
            #expect((draft.validate() == nil) == item.expectedValid)
        }
        for item in fixture.queueTransitionCases {
            let err: String?
            switch item.queue {
            case "venue_change_request":
                err = ModerationTransitionValidator.validateVenueRequestTransition(
                    currentStatus: item.currentStatus,
                    action: item.action,
                    note: item.note
                )
            case "problem_report":
                err = ModerationTransitionValidator.validateProblemReportTransition(
                    targetStatus: item.action,
                    note: item.note
                )
            default:
                err = ModerationTransitionValidator.validateContentFlagTransition(
                    currentStatus: item.currentStatus,
                    targetStatus: item.action
                )
            }
            #expect((err == nil) == item.expectedValid)
        }
        for item in fixture.forumModerationTransitionCases {
            let patch = ForumThreadModerationPatch(
                isPinned: item.patchPinned,
                isLocked: item.patchLocked,
                isHidden: item.patchHidden
            )
            #expect(patch.hasChanges)
            #expect((item.patchPinned ?? item.initialPinned) == item.expectedPinned)
            #expect((item.patchLocked ?? item.initialLocked) == item.expectedLocked)
            #expect((item.patchHidden ?? item.initialHidden) == item.expectedHidden)
        }
    }
}
