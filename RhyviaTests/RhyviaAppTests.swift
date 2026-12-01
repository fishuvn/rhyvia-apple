import Foundation
import Testing
import RhyviaAppShell
import RhyviaAuth
import RhyviaCore

@Suite("RhyviaApp iOS Simulator Smoke Tests")
struct RhyviaAppTests {
    @Test("Exposes canonical top-level destinations on iOS/iPadOS")
    func exposesCanonicalDestinations() {
        #expect(TopLevelDestination.allCases.map(\.id) == ["map", "games", "songs", "community", "profile"])
    }

    @Test("Parses Universal Link OAuth callback on iOS/iPadOS")
    func parsesUniversalLinkCallback() throws {
        let url = try #require(URL(string: "https://rhyvia.app/auth/callback?code=sim1&state=st1"))
        #expect(AuthCallbackParser.parse(url) == .authorizationCode(code: "sim1", state: "st1"))
    }

    @Test("Evaluates version gate cleanly on iOS/iPadOS")
    func evaluatesVersionGate() {
        let meta = MobileMetaResponse(
            apiVersion: 1,
            canonicalDomain: "https://rhyvia.app",
            configured: true,
            minVersion: .init(androidVersionCode: 1, iosBuild: 1),
            recommendedVersion: .init(androidVersionCode: 1, iosBuild: 1),
            maintenance: .init(active: false, message: nil),
            mapStyles: .init(
                light: "https://tiles.openfreemap.org/styles/liberty",
                dark: "https://tiles.openfreemap.org/styles/dark"
            ),
            featureFlags: .init()
        )
        #expect(VersionGateEvaluator.evaluate(currentBuild: 1, meta: meta) == .upToDate)
    }

    @Test("Builds YouTube gameplay search URLs with exact backend parity on iOS/iPadOS")
    func verifiesYoutubeParityOnSimulator() {
        let url = YoutubeQueryBuilder.buildGameplaySearchURL(
            gameName: "maimai DX",
            title: "☆*:.｡. o(≧▽≦)o .｡.:*☆",
            difficulty: "MASTER",
            chartType: "DX"
        )
        let expected = "https://www.youtube.com/results?search_query="
            + "maimai+DX+%E2%98%86*%3A.%EF%BD%A1.+o%28%E2%89%A7%E2%96%BD%E2%89%A6%29o+"
            + ".%EF%BD%A1.%3A*%E2%98%86+MASTER+DX+gameplay"
        #expect(url == expected)
        #expect(YoutubeQueryBuilder.sanitizeCuratedYoutubeURL("javascript:alert(1)") == nil)
        #expect(YoutubeQueryBuilder.parseLevelValue("13+") == 13.7)
    }
}
