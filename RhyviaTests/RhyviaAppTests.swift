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
}
