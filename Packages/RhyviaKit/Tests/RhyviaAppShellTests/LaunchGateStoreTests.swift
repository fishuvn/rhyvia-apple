import Foundation
import Testing
@testable import RhyviaAppShell
@testable import RhyviaCore

private actor SequencedMetaResponses {
    private var items: [Result<MobileMetaResponse, AppError>]

    init(_ items: [Result<MobileMetaResponse, AppError>]) {
        self.items = items
    }

    func next() -> Result<MobileMetaResponse, AppError> {
        guard !items.isEmpty else {
            return .failure(AppError(code: .unavailable, message: "No scripted response", retryable: true))
        }
        return items.removeFirst()
    }
}

@Suite("LaunchGateStore & Build Version Resolution")
@MainActor
struct LaunchGateStoreTests {
    private func makeMeta(
        minBuild: Int = 1,
        recommendedBuild: Int = 1,
        maintenanceActive: Bool = false,
        maintenanceMessage: String? = nil,
        lightStyle: String = "https://tiles.openfreemap.org/styles/liberty",
        darkStyle: String = "https://tiles.openfreemap.org/styles/dark"
    ) -> MobileMetaResponse {
        MobileMetaResponse(
            apiVersion: 1,
            canonicalDomain: "https://rhyvia.fishu.io.vn",
            configured: true,
            minVersion: MobileMetaResponse.VersionThreshold(androidVersionCode: 1, iosBuild: minBuild),
            recommendedVersion: MobileMetaResponse.VersionThreshold(androidVersionCode: 1, iosBuild: recommendedBuild),
            maintenance: MobileMetaResponse.MaintenanceNotice(active: maintenanceActive, message: maintenanceMessage),
            mapStyles: MobileMetaResponse.MapStylesConfig(light: lightStyle, dark: darkStyle),
            featureFlags: MobileMetaResponse.FeatureFlags()
        )
    }

    @Test("Resolves CFBundleVersion integer safely with fallback 1")
    func resolvesBuildNumber() {
        #expect(RhyviaAppVersion.resolveBuild(infoDictionaryValue: "42") == 42)
        #expect(RhyviaAppVersion.resolveBuild(infoDictionaryValue: " 7 ") == 7)
        #expect(RhyviaAppVersion.resolveBuild(infoDictionaryValue: "0") == 1)
        #expect(RhyviaAppVersion.resolveBuild(infoDictionaryValue: "$(CURRENT_PROJECT_VERSION)") == 1)
        #expect(RhyviaAppVersion.resolveBuild(infoDictionaryValue: nil) == 1)
    }

    @Test("Initial offline and 503 failures stay recoverable and retry hydrates decision and map styles")
    func offlineAnd503RecoveryHydratesMapStyles() async {
        let scripted = SequencedMetaResponses([
            .failure(AppError(code: .unavailable, message: "Offline", retryable: true)),
            .failure(AppError(code: .unavailable, message: "HTTP 503", retryable: true)),
            .success(
                makeMeta(
                    recommendedBuild: 3,
                    lightStyle: "https://tiles.openfreemap.org/styles/custom-light",
                    darkStyle: "https://tiles.openfreemap.org/styles/custom-dark"
                )
            ),
        ])
        let store = LaunchGateStore(currentBuild: 1) { await scripted.next() }

        await store.refresh()
        #expect(store.versionCheckUnavailable == true)
        #expect(store.isBlocking == false)
        #expect(store.decision == .upToDate)
        #expect(store.mapStyles == nil)

        await store.refresh()
        #expect(store.versionCheckUnavailable == true)
        #expect(store.isBlocking == false)

        await store.refresh()
        #expect(store.versionCheckUnavailable == false)
        #expect(store.decision == .softUpdateRecommended(recommendedBuild: 3))
        #expect(store.mapStyles?.light == "https://tiles.openfreemap.org/styles/custom-light")

        store.dismissSoftUpdate()
        #expect(store.softUpdateDismissed == true)
    }

    @Test("Preserves server-confirmed maintenance block through failed retry and clears on recovery")
    func preservesMaintenanceBlockAcrossFailedRetry() async {
        let scripted = SequencedMetaResponses([
            .success(makeMeta(maintenanceActive: true, maintenanceMessage: "DB upgrade")),
            .failure(AppError(code: .unavailable, message: "HTTP 503", retryable: true)),
            .success(makeMeta(maintenanceActive: false)),
        ])
        let store = LaunchGateStore(currentBuild: 2) { await scripted.next() }

        await store.refresh()
        #expect(store.isBlocking == true)
        #expect(store.decision == .maintenanceBlocked(message: "DB upgrade"))

        await store.refresh()
        #expect(store.isBlocking == true)
        #expect(store.decision == .maintenanceBlocked(message: "DB upgrade"))
        #expect(store.retryErrorMessage == "HTTP 503")
        #expect(store.versionCheckUnavailable == false)

        await store.refresh()
        #expect(store.isBlocking == false)
        #expect(store.decision == .upToDate)
        #expect(store.retryErrorMessage == nil)
    }

    @Test("Preserves server-confirmed hard update block through failed retry")
    func preservesHardUpdateBlockAcrossFailedRetry() async {
        let scripted = SequencedMetaResponses([
            .success(makeMeta(minBuild: 5, recommendedBuild: 5)),
            .failure(AppError(code: .unavailable, message: "No network", retryable: true)),
        ])
        let store = LaunchGateStore(currentBuild: 2) { await scripted.next() }

        await store.refresh()
        #expect(store.isBlocking == true)
        #expect(store.decision == .hardUpdateRequired(minBuild: 5))

        await store.refresh()
        #expect(store.isBlocking == true)
        #expect(store.decision == .hardUpdateRequired(minBuild: 5))
        #expect(store.retryErrorMessage == "No network")
    }
}
