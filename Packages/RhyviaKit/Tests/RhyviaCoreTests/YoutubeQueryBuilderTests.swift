import Foundation
import Testing
import RhyviaCore

private struct GoldenYoutubeVectors: Decodable {
    struct SearchVector: Decodable {
        let name: String
        let gameName: String
        let title: String
        let difficulty: String?
        let chartType: String?
        let expectedUrl: String
    }

    struct SanitizeVector: Decodable {
        let raw: String
        let expected: String?
    }

    struct LevelVector: Decodable {
        let raw: String
        let expected: Double?
    }

    let search: [SearchVector]
    let sanitize: [SanitizeVector]
    let level: [LevelVector]
}

@Suite("YoutubeQueryBuilder Golden Parity")
struct YoutubeQueryBuilderTests {
    private func loadVectors() throws -> GoldenYoutubeVectors {
        let url = try #require(
            Bundle.module.url(
                forResource: "youtube-golden-vectors.v1",
                withExtension: "json",
                subdirectory: "Fixtures"
            )
        )
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(GoldenYoutubeVectors.self, from: data)
    }

    @Test("Matches backend lib/songs/youtube.ts golden search URL vectors byte-for-byte")
    func matchesGoldenSearchVectors() throws {
        let vectors = try loadVectors()
        #expect(!vectors.search.isEmpty)
        for vector in vectors.search {
            let actual = YoutubeQueryBuilder.buildGameplaySearchURL(
                gameName: vector.gameName,
                title: vector.title,
                difficulty: vector.difficulty,
                chartType: vector.chartType
            )
            #expect(actual == vector.expectedUrl, "Mismatch on vector \(vector.name)")
        }
    }

    @Test("Matches backend curated YouTube URL sanitization golden vectors")
    func matchesGoldenSanitizeVectors() throws {
        let vectors = try loadVectors()
        #expect(!vectors.sanitize.isEmpty)
        for vector in vectors.sanitize {
            let actual = YoutubeQueryBuilder.sanitizeCuratedYoutubeURL(vector.raw)
            #expect(actual == vector.expected, "Mismatch on raw URL \(vector.raw)")
        }
        #expect(YoutubeQueryBuilder.sanitizeCuratedYoutubeURL(nil) == nil)
    }

    @Test("Matches backend chart level parser golden vectors")
    func matchesGoldenLevelVectors() throws {
        let vectors = try loadVectors()
        #expect(!vectors.level.isEmpty)
        for vector in vectors.level {
            let actual = YoutubeQueryBuilder.parseLevelValue(vector.raw)
            #expect(actual == vector.expected, "Mismatch on level \(vector.raw)")
        }
        #expect(YoutubeQueryBuilder.parseLevelValue(nil) == nil)
    }
}
