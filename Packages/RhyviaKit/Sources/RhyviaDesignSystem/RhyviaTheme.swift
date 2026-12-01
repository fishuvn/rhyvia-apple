import SwiftUI

/// Daylight & Night Editorial Cartography semantic colors ported from RHYVIA DESIGN.md.
public enum RhyviaColor {
    public static let paperCanvas = Color(red: 0.969, green: 0.961, blue: 0.941)
    public static let nightCanvas = Color(red: 0.063, green: 0.075, blue: 0.094)
    public static let terracotta = Color(red: 0.784, green: 0.294, blue: 0.192)
    public static let nightTerracotta = Color(red: 0.898, green: 0.420, blue: 0.306)
    public static let cobalt = Color(red: 0.129, green: 0.322, blue: 0.639)
    public static let sage = Color(red: 0.122, green: 0.478, blue: 0.322)
    public static let amber = Color(red: 0.706, green: 0.325, blue: 0.035)
}

public enum StatusTone: String, Sendable {
    case healthy
    case warning
    case critical
}

/// WCAG 2.2 AA non-color-only status pill: always combines icon + explicit text + semantic color.
public struct StatusPill: View {
    private let label: String
    private let tone: StatusTone

    public init(label: String, tone: StatusTone) {
        self.label = label
        self.tone = tone
    }

    private var iconName: String {
        switch tone {
        case .healthy: "checkmark.circle"
        case .warning: "exclamationmark.triangle"
        case .critical: "xmark.octagon"
        }
    }

    private var tintColor: Color {
        switch tone {
        case .healthy: RhyviaColor.sage
        case .warning: RhyviaColor.amber
        case .critical: Color.red
        }
    }

    public var body: some View {
        HStack(spacing: 6) {
            Image(systemName: iconName)
                .font(.caption.weight(.semibold))
                .accessibilityHidden(true)
            Text(label)
                .font(.caption.monospaced().weight(.medium))
        }
        .foregroundStyle(tintColor)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tintColor.opacity(0.14), in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(tone.rawValue) status: \(label)")
    }
}
