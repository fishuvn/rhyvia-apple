import Testing
@testable import RhyviaAppShell

@Suite("AdaptiveNavigation")
struct AdaptiveNavigationTests {
    @Test("Exposes all 4 canonical RHYVIA destinations in stable order")
    func canonicalDestinations() {
        let ids = TopLevelDestination.allCases.map(\.id)
        #expect(ids == ["map", "songs", "community", "profile"])
    }

    @Test("Every destination has distinct artwork without relying on color")
    func artworkHasUniqueSymbols() {
        let icons = ArcadeScene.allCases.map { $0.symbol }
        #expect(Set(icons).count == TopLevelDestination.allCases.count)
    }
}
