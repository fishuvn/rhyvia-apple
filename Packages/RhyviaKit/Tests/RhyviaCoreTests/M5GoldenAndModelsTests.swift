import Foundation
import Testing
@testable import RhyviaCore

private struct M5GoldenFixture: Decodable {
    let version: String
    let markdownCases: [M5MarkdownCase]
    let forumDeepLinkCases: [M5ForumDeepLinkCase]
}

private struct M5MarkdownCase: Decodable {
    let name: String
    let input: String
    let expectedBlockTypes: [String]
    let expectedSafeLinks: [String]
    let expectedPlainTextContains: [String]
    let forbiddenPlainTextContains: [String]
}

private struct M5ForumDeepLinkCase: Decodable {
    let rawPath: String
    let valid: Bool
    let threadId: String?
    let postId: String?
}

@Suite("M5 Golden Fixtures, Safe Markdown & Forum/Profile Validation")
struct M5GoldenAndModelsTests {
    private func loadGoldenFixture() throws -> M5GoldenFixture {
        let url = try #require(
            Bundle.module.url(
                forResource: "m5-markdown-and-forum-golden.v1",
                withExtension: "json",
                subdirectory: "Fixtures"
            )
        )
        return try JSONDecoder().decode(M5GoldenFixture.self, from: try Data(contentsOf: url))
    }

    @Test("Shared M5 golden fixture verifies safe Markdown parsing and unsafe scheme demotion")
    func safeMarkdownGoldenParity() throws {
        let fixture = try loadGoldenFixture()
        #expect(!fixture.markdownCases.isEmpty)
        for item in fixture.markdownCases {
            let blocks = SafeMarkdownParser.parse(item.input)
            #expect(blocks.map(\.kindName) == item.expectedBlockTypes)
            #expect(SafeMarkdownParser.extractSafeLinks(blocks) == item.expectedSafeLinks)
            let plain = SafeMarkdownParser.extractPlainText(blocks)
            for expected in item.expectedPlainTextContains {
                #expect(plain.contains(expected))
            }
            for forbidden in item.forbiddenPlainTextContains {
                #expect(!plain.contains(forbidden))
            }
        }
    }

    @Test("Shared M5 golden fixture verifies forum deep-link validation")
    func forumDeepLinksGoldenParity() throws {
        let fixture = try loadGoldenFixture()
        for item in fixture.forumDeepLinkCases {
            let parsed = DeepLinkValidator.parse(item.rawPath)
            if item.valid {
                #expect(parsed == .forumThread(threadID: item.threadId ?? "", postID: item.postId))
            } else {
                #expect(parsed == nil)
            }
        }
    }

    @Test("Forum drafts, profile edit draft, and account deletion contract enforce backend limits")
    func forumAndProfileValidation() {
        let catID = "00000000-0000-4000-8000-000000000001"
        let threadID = "11111111-1111-4111-8111-111111111111"
        #expect(ForumThreadDraft(categoryID: catID, title: "Hi", body: "Valid body text").validate() != nil)
        #expect(ForumThreadDraft(categoryID: catID, title: "Valid", body: "1234").validate() != nil)
        #expect(ForumThreadDraft(categoryID: catID, title: "Valid", body: "Valid body").validate() == nil)

        #expect(ForumReplyDraft(threadID: threadID, body: "   ").validate() != nil)
        #expect(ForumReplyDraft(threadID: threadID, body: "Nice cabinet!").validate() == nil)

        #expect(ProfileEditDraft(username: "ab").validate() != nil)
        #expect(ProfileEditDraft(username: "bad user!").validate() != nil)
        #expect(ProfileEditDraft(username: "rhyvia_player", homeCountry: "JPN").validate() != nil)
        #expect(
            ProfileEditDraft(username: "rhyvia_player", displayName: "Rhyvia", homeCountry: "jp").validate() == nil
        )
        #expect(AccountDeletionContract.isConfirmationValid("DELETE") == true)
        #expect(AccountDeletionContract.isConfirmationValid("delete") == false)
    }
}
