import Foundation

public struct GamePresetMetadata: Equatable, Sendable {
    public let slug: String
    public let levelScale: String
    public let chartTypes: [String]
    public let difficulties: [String]

    public init(slug: String, levelScale: String, chartTypes: [String], difficulties: [String]) {
        self.slug = slug
        self.levelScale = levelScale
        self.chartTypes = chartTypes
        self.difficulties = difficulties
    }
}

/// Fallback display catalog matching maimap/lib/data/games-catalog.ts & game-presets.ts.
/// Used strictly for unconfigured/offline display scaffolding; never fabricates songs or charts.
public enum CanonicalGamesCatalog {
    public static let defaultGames: [Game] = [
        Game(id: "canonical-maimai-dx", slug: "maimai-dx", name: "maimai DX", shortName: "maimai DX",
             publisher: "SEGA", accentColor: "#38BDF8", sortOrder: 1),
        Game(id: "canonical-chunithm", slug: "chunithm", name: "CHUNITHM", shortName: "CHUNITHM",
             publisher: "SEGA", accentColor: "#FACC15", sortOrder: 2),
        Game(id: "canonical-ongeki", slug: "ongeki", name: "O.N.G.E.K.I.", shortName: "O.N.G.E.K.I.",
             publisher: "SEGA", accentColor: "#F472B6", sortOrder: 3),
        Game(id: "canonical-sound-voltex", slug: "sound-voltex", name: "SOUND VOLTEX", shortName: "SDVX",
             publisher: "KONAMI", accentColor: "#EC4899", sortOrder: 4),
        Game(id: "canonical-ddr", slug: "ddr", name: "DanceDanceRevolution", shortName: "DDR",
             publisher: "KONAMI", accentColor: "#22C55E", sortOrder: 5),
        Game(id: "canonical-beatmania-iidx", slug: "beatmania-iidx", name: "beatmania IIDX", shortName: "IIDX",
             publisher: "KONAMI", accentColor: "#6366F1", sortOrder: 6),
        Game(id: "canonical-taiko-no-tatsujin", slug: "taiko-no-tatsujin", name: "Taiko no Tatsujin",
             shortName: "Taiko", publisher: "Bandai Namco", accentColor: "#EF4444", sortOrder: 7),
        Game(id: "canonical-pump-it-up", slug: "pump-it-up", name: "Pump It Up", shortName: "PIU",
             publisher: "Andamiro", accentColor: "#F97316", sortOrder: 8),
        Game(id: "canonical-wacca", slug: "wacca", name: "WACCA", shortName: "WACCA",
             publisher: "Marvelous", accentColor: "#A855F7", sortOrder: 9),
        Game(id: "canonical-jubeat", slug: "jubeat", name: "jubeat", shortName: "jubeat",
             publisher: "KONAMI", accentColor: "#14B8A6", sortOrder: 10),
        Game(id: "canonical-popn-music", slug: "popn-music", name: "pop'n music", shortName: "pop'n",
             publisher: "KONAMI", accentColor: "#F59E0B", sortOrder: 11),
        Game(id: "canonical-gitadora", slug: "gitadora", name: "GITADORA", shortName: "GITADORA",
             publisher: "KONAMI", accentColor: "#8B5CF6", sortOrder: 12),
        Game(id: "canonical-groove-coaster", slug: "groove-coaster", name: "GROOVE COASTER",
             shortName: "Groove Coaster", publisher: "TAITO", accentColor: "#06B6D4", sortOrder: 13),
        Game(id: "canonical-dancerush-stardom", slug: "dancerush-stardom", name: "DANCERUSH STARDOM",
             shortName: "DANCERUSH", publisher: "KONAMI", accentColor: "#EC4899", sortOrder: 14),
    ]

    private static let defaultPreset = GamePresetMetadata(
        slug: "default",
        levelScale: "1–15",
        chartTypes: ["STD"],
        difficulties: ["EASY", "NORMAL", "HARD", "EXPERT", "MASTER"]
    )

    private static let presetsBySlug: [String: GamePresetMetadata] = Dictionary(
        uniqueKeysWithValues: [
            GamePresetMetadata(slug: "maimai-dx", levelScale: "1–15 (with +)", chartTypes: ["DX", "STD"],
                               difficulties: ["BASIC", "ADVANCED", "EXPERT", "MASTER", "RE:MASTER"]),
            GamePresetMetadata(slug: "chunithm", levelScale: "1–15+", chartTypes: ["STD", "WE"],
                               difficulties: ["BASIC", "ADVANCED", "EXPERT", "MASTER", "ULTIMA"]),
            GamePresetMetadata(slug: "ongeki", levelScale: "1–15+", chartTypes: ["STD"],
                               difficulties: ["BASIC", "ADVANCED", "EXPERT", "MASTER", "LUNATIC"]),
            GamePresetMetadata(slug: "sound-voltex", levelScale: "1–20", chartTypes: ["STD"],
                               difficulties: ["NOV", "ADV", "EXH", "MXM", "INF", "GRV", "HVN", "VVD", "XCD", "ULT"]),
            GamePresetMetadata(slug: "ddr", levelScale: "1–20", chartTypes: ["SP", "DP"],
                               difficulties: ["BEGINNER", "BASIC", "DIFFICULT", "EXPERT", "CHALLENGE"]),
            GamePresetMetadata(slug: "beatmania-iidx", levelScale: "☆1–☆12", chartTypes: ["SP", "DP"],
                               difficulties: ["BEGINNER", "NORMAL", "HYPER", "ANOTHER", "LEGGENDARIA"]),
            GamePresetMetadata(slug: "taiko-no-tatsujin", levelScale: "★1–★10", chartTypes: ["STD", "URA"],
                               difficulties: ["KANTAN", "FUTSUU", "MUZUKASHII", "ONI", "URA"]),
            GamePresetMetadata(slug: "pump-it-up", levelScale: "1–28", chartTypes: ["SINGLE", "DOUBLE", "CO-OP"],
                               difficulties: ["S16", "S20", "D18", "D22", "CO-OP"]),
            GamePresetMetadata(slug: "wacca", levelScale: "1–15 (with +)", chartTypes: ["STD"],
                               difficulties: ["NORMAL", "HARD", "EXPERT", "INFERNO"]),
            GamePresetMetadata(slug: "jubeat", levelScale: "1–10.9", chartTypes: ["STD", "HARD"],
                               difficulties: ["BASIC", "ADVANCED", "EXTREME"]),
            GamePresetMetadata(slug: "popn-music", levelScale: "1–50", chartTypes: ["STD"],
                               difficulties: ["EASY", "NORMAL", "HYPER", "EX"]),
            GamePresetMetadata(slug: "gitadora", levelScale: "1.00–9.99", chartTypes: ["GUITAR", "BASS", "DRUM"],
                               difficulties: ["BASIC", "ADVANCED", "EXTREME", "MASTER"]),
            GamePresetMetadata(slug: "groove-coaster", levelScale: "1–15", chartTypes: ["STD"],
                               difficulties: ["SIMPLE", "NORMAL", "HARD", "EXTRA"]),
            GamePresetMetadata(slug: "dancerush-stardom", levelScale: "1–10", chartTypes: ["STD"],
                               difficulties: ["SIMPLE", "NORMAL"]),
        ].map { ($0.slug, $0) }
    )

    public static func preset(for slug: String?) -> GamePresetMetadata {
        guard let normalized = slug?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              let preset = presetsBySlug[normalized] else {
            return defaultPreset
        }
        return preset
    }
}
