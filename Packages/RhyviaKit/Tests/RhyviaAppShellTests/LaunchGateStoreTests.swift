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
            featureFlags: MobileMetaResponse.FeatureFlags(),
            updatedAt: "2026-12-10T00:00:00Z"
        )
    }

    private func makeFallbackMeta(configured: Bool = true) -> MobileMetaResponse {
        MobileMetaResponse(
            apiVersion: 1,
            canonicalDomain: "https://rhyvia.fishu.io.vn",
            configured: configured,
            minVersion: MobileMetaResponse.VersionThreshold(androidVersionCode: 1, iosBuild: 1),
            recommendedVersion: MobileMetaResponse.VersionThreshold(androidVersionCode: 1, iosBuild: 1),
            maintenance: MobileMetaResponse.MaintenanceNotice(active: false, message: nil),
            mapStyles: MobileMetaResponse.MapStylesConfig(
                light: "https://tiles.openfreemap.org/styles/liberty",
                dark: "https://tiles.openfreemap.org/styles/dark"
            ),
            featureFlags: MobileMetaResponse.FeatureFlags(),
            updatedAt: nil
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

    @Test("Treats fallback metadata as unavailable and preserves confirmed maintenance block and map styles")
    func fallbackMetadataPreservesMaintenanceBlockUntilAuthoritative() async {
        let confirmedLight = "https://tiles.openfreemap.org/styles/confirmed-light"
        let confirmedDark = "https://tiles.openfreemap.org/styles/confirmed-dark"
        let clearedLight = "https://tiles.openfreemap.org/styles/cleared-light"
        let clearedDark = "https://tiles.openfreemap.org/styles/cleared-dark"
        let scripted = SequencedMetaResponses([
            .success(makeFallbackMeta(configured: true)),
            .success(
                makeMeta(
                    maintenanceActive: true,
                    maintenanceMessage: "Scheduled maintenance",
                    lightStyle: confirmedLight,
                    darkStyle: confirmedDark
                )
            ),
            .success(makeFallbackMeta(configured: true)),
            .success(makeFallbackMeta(configured: false)),
            .success(makeMeta(maintenanceActive: false, lightStyle: clearedLight, darkStyle: clearedDark)),
        ])
        let store = LaunchGateStore(currentBuild: 2) { await scripted.next() }

        await store.refresh()
        #expect(store.versionCheckUnavailable == true)
        #expect(store.isBlocking == false)
        #expect(store.mapStyles == nil)

        await store.refresh()
        #expect(store.isBlocking == true)
        #expect(store.decision == .maintenanceBlocked(message: "Scheduled maintenance"))
        #expect(store.mapStyles?.light == confirmedLight)

        await store.refresh()
        #expect(store.isBlocking == true)
        #expect(store.decision == .maintenanceBlocked(message: "Scheduled maintenance"))
        #expect(store.mapStyles?.light == confirmedLight)
        #expect(store.retryErrorMessage == "Version check unavailable.")

        await store.refresh()
        #expect(store.isBlocking == true)
        #expect(store.mapStyles?.light == confirmedLight)

        await store.refresh()
        #expect(store.isBlocking == false)
        #expect(store.versionCheckUnavailable == false)
        #expect(store.decision == .upToDate)
        #expect(store.mapStyles?.light == clearedLight)
    }

    @Test("Preserves hard update block on fallback metadata until authoritative response lifts it")
    func fallbackMetadataPreservesHardUpdateBlockUntilAuthoritative() async {
        let confirmedLight = "https://tiles.openfreemap.org/styles/hard-light"
        let confirmedDark = "https://tiles.openfreemap.org/styles/hard-dark"
        let scripted = SequencedMetaResponses([
            .success(makeMeta(minBuild: 5, recommendedBuild: 5, lightStyle: confirmedLight, darkStyle: confirmedDark)),
            .success(makeFallbackMeta(configured: true)),
            .success(makeMeta(minBuild: 1, recommendedBuild: 1)),
        ])
        let store = LaunchGateStore(currentBuild: 2) { await scripted.next() }

        await store.refresh()
        #expect(store.decision == .hardUpdateRequired(minBuild: 5))
        #expect(store.mapStyles?.light == confirmedLight)

        await store.refresh()
        #expect(store.isBlocking == true)
        #expect(store.decision == .hardUpdateRequired(minBuild: 5))
        #expect(store.mapStyles?.light == confirmedLight)

        await store.refresh()
        #expect(store.isBlocking == false)
        #expect(store.decision == .upToDate)
    }
}
