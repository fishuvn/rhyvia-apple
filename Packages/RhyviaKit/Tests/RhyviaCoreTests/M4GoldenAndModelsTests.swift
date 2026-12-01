import Foundation
import Testing
import RhyviaCore

private struct M4GoldenFixture: Decodable {
    struct DeepLinkCase: Decodable {
        let input: String
        let valid: Bool
        let kind: String?
        let slug: String?
        let threadId: String?
        let postId: String?
        let tab: String?
    }
    let version: Int
    let deepLinks: [DeepLinkCase]
}

@Suite("M4 Golden Deep Links & Domain Models")
struct M4GoldenAndModelsTests {
    @Test("DeepLinkValidator matches every shared golden allow and reject vector")
    func deepLinkGoldenParity() throws {
        let url = try #require(
            Bundle.module.url(
                forResource: "m4-deeplink-and-error-golden.v1",
                withExtension: "json",
                subdirectory: "Fixtures"
            )
        )
        let data = try Data(contentsOf: url)
        let fixture = try JSONDecoder().decode(M4GoldenFixture.self, from: data)
        #expect(!fixture.deepLinks.isEmpty)

        for item in fixture.deepLinks {
            let parsed = DeepLinkValidator.parse(item.input)
            if !item.valid {
                #expect(parsed == nil)
            } else {
                #expect(parsed != nil)
                switch item.kind {
                case "venue_detail":
                    #expect(parsed == .venueDetail(slug: item.slug ?? ""))
                case "map":
                    #expect(parsed == .map)
                case "songs":
                    #expect(parsed == .songs)
                case "forum_thread":
                    #expect(parsed == .forumThread(threadID: item.threadId ?? "", postID: item.postId))
                case "profile":
                    #expect(parsed == .profile(tab: item.tab))
                default:
                    Issue.record("Unexpected deep link kind: \(item.kind ?? "<nil>")")
                }
            }
        }
    }

    @Test("ProblemReportDraft and VenueChangeRequestDraft enforce backend SQL constraints")
    func draftValidation() {
        let venueID = "11111111-1111-4111-8111-111111111111"
        let badReport = ProblemReportDraft(venueID: venueID, title: "ab", description: "1234")
        #expect(badReport.validate() != nil)

        let goodReport = ProblemReportDraft(
            venueID: venueID,
            category: .hardwareIssue,
            severity: .high,
            title: "Button 3 stuck",
            description: "Button 3 sticks intermittently on cabinet 1."
        )
        #expect(goodReport.validate() == nil)

        let badCreate = VenueChangeRequestDraft(
            requestType: .createVenue,
            venueID: venueID,
            reason: "Adding arcade",
            payload: VenueChangePayload(name: "Arcade")
        )
        #expect(badCreate.validate() != nil)

        let goodUpdate = VenueChangeRequestDraft(
            requestType: .updateVenue,
            venueID: venueID,
            reason: "Updated hours",
            payload: VenueChangePayload(hoursText: "10:00-23:00")
        )
        #expect(goodUpdate.validate() == nil)
    }

    @Test("PushTokenSecurity formats APNs hex, hashes install ID, and redacts raw tokens")
    func pushTokenSecurity() {
        let bytes = Data([0xDE, 0xAD, 0xBE, 0xEF, 0x01, 0x23])
        #expect(PushTokenSecurity.formatAPNsDeviceToken(bytes) == "deadbeef0123")

        let hash1 = PushTokenSecurity.sha256Hex("install-id-12345")
        let hash2 = PushTokenSecurity.sha256Hex("install-id-12345")
        #expect(hash1.count == 64)
        #expect(hash1 == hash2)
        #expect(!PushTokenSecurity.redactTokenForLogs("secret_apns_token_12345").contains("secret_apns"))

        let badPairing = PushTokenRegistrationRequest(
            platform: .ios,
            provider: .fcm,
            environment: .sandbox,
            token: String(repeating: "a", count: 64),
            deviceIDHash: hash1,
            appVersion: "0.4.0"
        )
        #expect(badPairing.validate() != nil)
    }
}
