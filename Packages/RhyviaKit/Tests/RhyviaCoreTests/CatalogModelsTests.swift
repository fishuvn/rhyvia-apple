import Testing
import RhyviaCore

@Suite("CatalogModels")
struct CatalogModelsTests {
    @Test("Normalizes query bounds, swaps inverted levels, and rejects invalid slugs")
    func normalizesSearchQuery() {
        let raw = SongSearchQuery(
            gameSlug: "  MAIMAI-DX  ",
            query: "  Altale  ",
            genre: "  GAME & VARIETY  ",
            difficulty: "  master  ",
            minLevel: 14.84,
            maxLevel: 12.16,
            version: "  PRiSM  ",
            sort: .levelDesc,
            page: -3,
            limit: 500,
            includeFacets: true
        )
        let normalized = raw.normalized()

        #expect(normalized.gameSlug == "maimai-dx")
        #expect(normalized.query == "Altale")
        #expect(normalized.genre == "GAME & VARIETY")
        #expect(normalized.difficulty == "MASTER")
        #expect(normalized.minLevel == 12.2)
        #expect(normalized.maxLevel == 14.8)
        #expect(normalized.version == "PRiSM")
        #expect(normalized.page == 1)
        #expect(normalized.limit == SongSearchQuery.maxLimit)
        #expect(normalized.includeFacets == true)

        let invalid = SongSearchQuery(gameSlug: "../etc/passwd").normalized()
        #expect(invalid.gameSlug == nil)
    }

    @Test("Falls back cleanly on unknown sort wire values")
    func handlesUnknownSortValues() {
        #expect(SongSortOption.fromWireValue("level_asc") == .levelAsc)
        #expect(SongSortOption.fromWireValue("future_sort_v2") == .releaseDateDesc)
        #expect(SongSortOption.fromWireValue(nil) == .releaseDateDesc)
    }

    @Test("Exposes canonical 14 games and per-game presets")
    func exposesCanonicalCatalog() {
        #expect(CanonicalGamesCatalog.defaultGames.count == 14)
        #expect(CanonicalGamesCatalog.preset(for: "maimai-dx").difficulties.contains("RE:MASTER"))
        #expect(CanonicalGamesCatalog.preset(for: "sound-voltex").levelScale == "1–20")
        #expect(CanonicalGamesCatalog.preset(for: "unknown-slug").chartTypes == ["STD"])
    }
}
