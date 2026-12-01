import Testing
import RhyviaAppShell

@Suite("AdaptiveNavigation")
struct AdaptiveNavigationTests {
    @Test("Exposes all 5 canonical RHYVIA destinations in stable order")
    func canonicalDestinations() {
        let ids = TopLevelDestination.allCases.map(\.id)
        #expect(ids == ["map", "games", "songs", "community", "profile"])
    }
}
