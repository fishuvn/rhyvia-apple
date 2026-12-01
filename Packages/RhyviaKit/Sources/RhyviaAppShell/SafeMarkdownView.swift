import SwiftUI
import RhyviaCore

/// Pure SwiftUI `AttributedString` Markdown renderer (zero WKWebView, zero raw HTML execution).
/// Strictly re-validates every link URL via `SafeMarkdownParser.normalizeSafeHTTPURL`.
public struct SafeMarkdownBodyView: View {
    private let blocks: [SafeBlock]

    public init(markdown: String) {
        self.blocks = SafeMarkdownParser.parse(markdown)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                renderBlock(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func renderBlock(_ block: SafeBlock) -> some View {
        switch block {
        case .heading(let level, let inlines):
            Text(Self.attributedString(from: inlines))
                .font(headingFont(level))
                .fontWeight(.bold)
        case .paragraph(let inlines):
            Text(Self.attributedString(from: inlines))
                .font(.body)
        case .bulletList(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, inlines in
                    HStack(alignment: .top, spacing: 6) {
                        Text("•").font(.body)
                        Text(Self.attributedString(from: inlines)).font(.body)
                    }
                }
            }
        case .codeBlock(let language, let code):
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    if let language, !language.isEmpty {
                        Text(language)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    Text(code)
                        .font(.caption.monospaced())
                }
                .padding(10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: .title3
        case 2: .headline
        default: .subheadline
        }
    }

    public static func attributedString(from inlines: [SafeInline]) -> AttributedString {
        var result = AttributedString()
        appendInlines(inlines, to: &result)
        return result
    }

    private static func appendInlines(_ inlines: [SafeInline], to target: inout AttributedString) {
        for inline in inlines {
            switch inline {
            case .text(let text):
                target.append(AttributedString(text))
            case .code(let code):
                var segment = AttributedString(code)
                segment.font = .body.monospaced()
                target.append(segment)
            case .bold(let children):
                var segment = AttributedString()
                appendInlines(children, to: &segment)
                segment.inlinePresentationIntent = .stronglyEmphasized
                target.append(segment)
            case .link(let label, let href):
                var segment = AttributedString(label)
                if let safe = SafeMarkdownParser.normalizeSafeHTTPURL(href),
                   let url = URL(string: safe) {
                    segment.link = url
                    segment.underlineStyle = .single
                }
                target.append(segment)
            }
        }
    }
}
