import SwiftUI

/// Daylight & Night Editorial Cartography semantic colors ported from RHYVIA DESIGN.md.
public enum RhyviaColor {
    public static let paperCanvas = Color(red: 0.969, green: 0.961, blue: 0.941)
    public static let nightCanvas = Color(red: 0.063, green: 0.075, blue: 0.094)
    public static let terracotta = Color(red: 0.77, green: 0.16, blue: 0.25)
    public static let nightTerracotta = Color(red: 1, green: 0.49, blue: 0.53)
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
    @Environment(\.colorScheme) private var colorScheme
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
        case .healthy: colorScheme == .dark ? .mint : RhyviaColor.sage
        case .warning: colorScheme == .dark ? .yellow : RhyviaColor.amber
        case .critical: Color.red
        }
    }

    public var body: some View {
        HStack(spacing: 6) {
            Image(systemName: iconName)
                .font(.caption.weight(.semibold))
                .accessibilityHidden(true)
            Text(label)
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(tintColor)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tintColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(tone.rawValue) status: \(label)")
    }
}
