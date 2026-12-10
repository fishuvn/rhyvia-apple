import Testing
import RhyviaCore

@Suite("VersionGateEvaluator")
struct VersionGateTests {
    private func makeMeta(
        minIOS: Int = 10,
        recIOS: Int = 15,
        maintenanceActive: Bool = false,
        maintenanceMessage: String? = nil
    ) -> MobileMetaResponse {
        MobileMetaResponse(
            apiVersion: 1,
            canonicalDomain: "https://rhyvia.fishu.io.vn",
            configured: true,
            minVersion: .init(androidVersionCode: 1, iosBuild: minIOS),
            recommendedVersion: .init(androidVersionCode: 1, iosBuild: recIOS),
            maintenance: .init(active: maintenanceActive, message: maintenanceMessage),
            mapStyles: .init(
                light: "https://tiles.openfreemap.org/styles/liberty",
                dark: "https://tiles.openfreemap.org/styles/dark"
            ),
            featureFlags: .init()
        )
    }

    @Test("Blocks when maintenance mode is active")
    func blocksDuringMaintenance() {
        let decision = VersionGateEvaluator.evaluate(
            currentBuild: 999,
            meta: makeMeta(maintenanceActive: true, maintenanceMessage: "Scheduled upgrade")
        )
        #expect(decision == .maintenanceBlocked(message: "Scheduled upgrade"))
    }

    @Test("Requires hard update below min iOS build")
    func requiresHardUpdate() {
        let decision = VersionGateEvaluator.evaluate(currentBuild: 9, meta: makeMeta())
        #expect(decision == .hardUpdateRequired(minBuild: 10))
    }

    @Test("Recommends soft update between min and recommended build")
    func recommendsSoftUpdate() {
        let decision = VersionGateEvaluator.evaluate(currentBuild: 12, meta: makeMeta())
        #expect(decision == .softUpdateRecommended(recommendedBuild: 15))
    }

    @Test("Returns up to date when current build meets recommended build")
    func returnsUpToDate() {
        let decision = VersionGateEvaluator.evaluate(currentBuild: 15, meta: makeMeta())
        #expect(decision == .upToDate)
    }
}
