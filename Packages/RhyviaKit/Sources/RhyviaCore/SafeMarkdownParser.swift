import Foundation

public indirect enum SafeInline: Equatable, Sendable {
    case text(String)
    case code(String)
    case bold([SafeInline])
    case link(label: String, href: String)
}

public enum SafeBlock: Equatable, Sendable {
    case heading(level: Int, inlines: [SafeInline])
    case paragraph([SafeInline])
    case bulletList([[SafeInline]])
    case codeBlock(language: String?, code: String)

    public var kindName: String {
        switch self {
        case .heading: "heading"
        case .paragraph: "paragraph"
        case .bulletList: "list"
        case .codeBlock: "codeblock"
        }
    }
}

/// Pure, linear-time structured Markdown parser matching `lib/markdown/sanitize.ts`.
/// Never executes raw HTML; rejects `javascript:`, `data:`, `file:`, `vbscript:`, relative `//`,
/// embedded credentials, backslashes, whitespace, and control characters.
public enum SafeMarkdownParser {
    private static let maxURLLength = 2048
    private static let maxInlineDepth = 2

    public static func normalizeSafeHTTPURL(_ raw: String?) -> String? {
        guard let raw, passesPreCheck(raw) else { return nil }
        guard let components = URLComponents(string: raw),
              let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              let url = components.url else {
            return nil
        }
        return url.absoluteString
    }

    private static func passesPreCheck(_ raw: String) -> Bool {
        guard !raw.isEmpty, raw.count <= maxURLLength else { return false }
        if raw.contains("\\") { return false }
        let lower = raw.lowercased()
        guard lower.hasPrefix("https://") || lower.hasPrefix("http://") else { return false }
        for scalar in raw.unicodeScalars {
            if scalar.value <= 0x1F || scalar.value == 0x7F || CharacterSet.whitespacesAndNewlines.contains(scalar) {
                return false
            }
        }
        return true
    }

    public static func parse(_ input: String) -> [SafeBlock] {
        let trimmedInput = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedInput.isEmpty else { return [] }
        let normalized = input.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var blocks: [SafeBlock] = []
        var paragraphLines: [String] = []
        var listItems: [[SafeInline]] = []
        var idx = 0

        while idx < lines.count {
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            if let lang = matchFenceLanguage(trimmed) {
                flushParagraph(&paragraphLines, into: &blocks)
                flushList(&listItems, into: &blocks)
                idx = consumeCodeBlock(lines: lines, startIndex: idx + 1, language: lang, blocks: &blocks)
            } else if trimmed.isEmpty {
                flushParagraph(&paragraphLines, into: &blocks)
                flushList(&listItems, into: &blocks)
                idx += 1
            } else {
                consumeTextLine(trimmed, paragraphLines: &paragraphLines, listItems: &listItems, blocks: &blocks)
                idx += 1
            }
        }
        flushParagraph(&paragraphLines, into: &blocks)
        flushList(&listItems, into: &blocks)
        return blocks
    }

    private static func consumeTextLine(
        _ trimmed: String,
        paragraphLines: inout [String],
        listItems: inout [[SafeInline]],
        blocks: inout [SafeBlock]
    ) {
        if let heading = matchHeading(trimmed) {
            flushParagraph(&paragraphLines, into: &blocks)
            flushList(&listItems, into: &blocks)
            blocks.append(.heading(level: heading.level, inlines: parseInlines(heading.content)))
        } else if let listContent = matchListItem(trimmed) {
            flushParagraph(&paragraphLines, into: &blocks)
            listItems.append(parseInlines(listContent))
        } else {
            flushList(&listItems, into: &blocks)
            paragraphLines.append(trimmed)
        }
    }

    private static func consumeCodeBlock(
        lines: [String],
        startIndex: Int,
        language: String?,
        blocks: inout [SafeBlock]
    ) -> Int {
        var codeLines: [String] = []
        var idx = startIndex
        while idx < lines.count {
            if lines[idx].trimmingCharacters(in: .whitespaces) == "```" {
                idx += 1
                break
            }
            codeLines.append(lines[idx])
            idx += 1
        }
        blocks.append(.codeBlock(language: language, code: codeLines.joined(separator: "\n")))
        return idx
    }

    private static func flushParagraph(_ lines: inout [String], into blocks: inout [SafeBlock]) {
        guard !lines.isEmpty else { return }
        let joined = lines.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        lines.removeAll()
        if !joined.isEmpty {
            blocks.append(.paragraph(parseInlines(joined)))
        }
    }

    private static func flushList(_ items: inout [[SafeInline]], into blocks: inout [SafeBlock]) {
        guard !items.isEmpty else { return }
        blocks.append(.bulletList(items))
        items.removeAll()
    }

    private static func matchFenceLanguage(_ line: String) -> String?? {
        guard line.hasPrefix("```") else { return nil }
        let rest = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        if rest.isEmpty { return .some(nil) }
        guard rest.count <= 24 else { return nil }
        let valid = rest.allSatisfy { char in
            char.isASCII && (char.isLetter || char.isNumber || char == "_" || char == "+" || char == "-")
        }
        return valid ? .some(rest) : nil
    }

    private static func matchHeading(_ line: String) -> (level: Int, content: String)? {
        var level = 0
        for char in line {
            if char == "#" { level += 1 } else { break }
        }
        guard (1...3).contains(level) else { return nil }
        let rest = line.dropFirst(level)
        guard rest.first == " " || rest.first == "\t" else { return nil }
        let content = rest.trimmingCharacters(in: .whitespaces)
        return content.isEmpty ? nil : (level, content)
    }

    private static func matchListItem(_ line: String) -> String? {
        guard line.hasPrefix("- ") || line.hasPrefix("* ") else { return nil }
        let content = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        return content.isEmpty ? nil : content
    }
}

public extension SafeMarkdownParser {
    static func parseInlines(_ input: String, depth: Int = 0) -> [SafeInline] {
        let chars = Array(input)
        var out: [SafeInline] = []
        var parenMemo: [Int: Int] = [:]
        var idx = 0
        while idx < chars.count {
            if let next = tryParseCode(chars, start: idx, out: &out) {
                idx = next
            } else if let next = tryParseLink(chars, start: idx, memo: &parenMemo, out: &out) {
                idx = next
            } else if let next = tryParseBold(chars, start: idx, depth: depth, out: &out) {
                idx = next
            } else {
                appendText(&out, String(chars[idx]))
                idx += 1
            }
        }
        return out
    }

    static func extractSafeLinks(_ blocks: [SafeBlock]) -> [String] {
        var links: [String] = []
        for block in blocks {
            switch block {
            case .heading(_, let inlines), .paragraph(let inlines):
                collectLinks(inlines, into: &links)
            case .bulletList(let items):
                for item in items { collectLinks(item, into: &links) }
            case .codeBlock:
                break
            }
        }
        return links
    }

    static func extractPlainText(_ blocks: [SafeBlock]) -> String {
        blocks.map { block in
            switch block {
            case .heading(_, let inlines), .paragraph(let inlines):
                flattenInlines(inlines)
            case .bulletList(let items):
                items.map(flattenInlines).joined(separator: "\n")
            case .codeBlock(_, let code):
                code
            }
        }.joined(separator: "\n")
    }
}

private extension SafeMarkdownParser {
    static func tryParseCode(_ chars: [Character], start: Int, out: inout [SafeInline]) -> Int? {
        guard chars[start] == "`" else { return nil }
        var end = start + 1
        while end < chars.count && chars[end] != "`" { end += 1 }
        guard end < chars.count, end > start + 1 else { return nil }
        out.append(.code(String(chars[(start + 1)..<end])))
        return end + 1
    }

    static func tryParseLink(
        _ chars: [Character],
        start: Int,
        memo: inout [Int: Int],
        out: inout [SafeInline]
    ) -> Int? {
        guard chars[start] == "[" else { return nil }
        var closeBracket = start + 1
        while closeBracket < chars.count && chars[closeBracket] != "]" { closeBracket += 1 }
        guard closeBracket < chars.count,
              closeBracket + 1 < chars.count,
              chars[closeBracket + 1] == "(" else { return nil }
        let closeParen = findMatchingParen(chars, openIndex: closeBracket + 1, memo: &memo)
        guard closeParen > closeBracket + 1 else { return nil }
        let label = String(chars[(start + 1)..<closeBracket])
        let rawURL = String(chars[(closeBracket + 2)..<closeParen]).trimmingCharacters(in: .whitespacesAndNewlines)
        if let safeHref = normalizeSafeHTTPURL(rawURL) {
            out.append(.link(label: label.isEmpty ? safeHref : label, href: safeHref))
        } else if !label.isEmpty {
            appendText(&out, label)
        }
        return closeParen + 1
    }

    static func tryParseBold(
        _ chars: [Character],
        start: Int,
        depth: Int,
        out: inout [SafeInline]
    ) -> Int? {
        guard depth < maxInlineDepth,
              start + 1 < chars.count,
              chars[start] == "*",
              chars[start + 1] == "*" else { return nil }
        var end = start + 2
        while end + 1 < chars.count {
            if chars[end] == "*" && chars[end + 1] == "*" {
                guard end > start + 2 else { return nil }
                let inner = String(chars[(start + 2)..<end])
                let children = parseInlines(inner, depth: depth + 1)
                if !children.isEmpty { out.append(.bold(children)) }
                return end + 2
            }
            end += 1
        }
        return nil
    }

    static func findMatchingParen(_ chars: [Character], openIndex: Int, memo: inout [Int: Int]) -> Int {
        if let cached = memo[openIndex] { return cached }
        let limit = min(chars.count, openIndex + maxURLLength + 2)
        var depth = 0
        var matched = -1
        for idx in openIndex..<limit {
            let char = chars[idx]
            if char == "(" {
                depth += 1
            } else if char == ")" {
                depth -= 1
                if depth == 0 {
                    matched = idx
                    break
                }
            } else if char == "\n" {
                break
            }
        }
        memo[openIndex] = matched
        return matched
    }

    static func appendText(_ out: inout [SafeInline], _ text: String) {
        guard !text.isEmpty else { return }
        if case .text(let prev) = out.last {
            out[out.count - 1] = .text(prev + text)
        } else {
            out.append(.text(text))
        }
    }

    static func collectLinks(_ inlines: [SafeInline], into out: inout [String]) {
        for inline in inlines {
            switch inline {
            case .link(_, let href): out.append(href)
            case .bold(let children): collectLinks(children, into: &out)
            case .text, .code: break
            }
        }
    }

    static func flattenInlines(_ inlines: [SafeInline]) -> String {
        inlines.map { inline in
            switch inline {
            case .text(let text): text
            case .code(let code): code
            case .link(let label, _): label
            case .bold(let children): flattenInlines(children)
            }
        }.joined()
    }
}
