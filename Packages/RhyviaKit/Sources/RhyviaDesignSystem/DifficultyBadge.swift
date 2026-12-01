import SwiftUI

public enum DifficultyTier: String, Equatable, Sendable {
    case entry
    case intermediate
    case advanced
    case extreme

    public static func classify(_ difficulty: String) -> DifficultyTier {
        let upper = difficulty.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if ["BASIC", "BEGINNER", "EASY", "NOV", "SIMPLE", "KANTAN"].contains(upper) {
            return .entry
        }
        if ["ADVANCED", "NORMAL", "ADV", "FUTSUU", "DIFFICULT", "HYPER", "HARD"].contains(upper) {
            return .intermediate
        }
        if ["EXPERT", "EXH", "MUZUKASHII", "ONI", "EXTREME", "ANOTHER", "MXM"].contains(upper) {
            return .advanced
        }
        return .extreme
    }

    public var symbolName: String {
        switch self {
        case .entry: "circle.fill"
        case .intermediate: "star.fill"
        case .advanced: "bolt.fill"
        case .extreme: "flame.fill"
        }
    }

    public var tintColor: Color {
        switch self {
        case .entry: RhyviaColor.sage
        case .intermediate: RhyviaColor.cobalt
        case .advanced: RhyviaColor.terracotta
        case .extreme: Color.red
        }
    }
}

public enum DifficultyBadgeFormatter {
    public static func label(difficulty: String, levelDisplay: String, chartType: String? = nil) -> String {
        let trimmedType = chartType?.trimmingCharacters(in: .whitespacesAndNewlines)
        let showType = trimmedType.flatMap { type in
            (!type.isEmpty && type.caseInsensitiveCompare("STD") != .orderedSame) ? type : nil
        }
        if let showType {
            return "\(showType) \(difficulty) \(levelDisplay)"
        }
        return "\(difficulty) \(levelDisplay)"
    }

    public static func accessibilityLabel(
        difficulty: String,
        levelDisplay: String,
        chartType: String? = nil
    ) -> String {
        let trimmedType = chartType?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmedType, !trimmedType.isEmpty {
            return "\(difficulty) \(trimmedType) chart, level \(levelDisplay)"
        }
        return "\(difficulty) chart, level \(levelDisplay)"
    }
}

/// WCAG 2.2 AA non-color-only difficulty badge:
/// Always combines distinct SF Symbol + explicit difficulty/chartType label + level + semantic color.
public struct DifficultyBadge: View {
    private let difficulty: String
    private let levelDisplay: String
    private let chartType: String?

    public init(difficulty: String, levelDisplay: String, chartType: String? = nil) {
        self.difficulty = difficulty
        self.levelDisplay = levelDisplay
        self.chartType = chartType
    }

    private var tier: DifficultyTier {
        DifficultyTier.classify(difficulty)
    }

    public var body: some View {
        HStack(spacing: 4) {
            Image(systemName: tier.symbolName)
                .font(.caption2.weight(.semibold))
                .accessibilityHidden(true)
            Text(DifficultyBadgeFormatter.label(
                difficulty: difficulty,
                levelDisplay: levelDisplay,
                chartType: chartType
            ))
                .font(.caption.monospaced().weight(.medium))
                .lineLimit(1)
        }
        .foregroundStyle(tier.tintColor)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(tier.tintColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            DifficultyBadgeFormatter.accessibilityLabel(
                difficulty: difficulty,
                levelDisplay: levelDisplay,
                chartType: chartType
            )
        )
    }
}
