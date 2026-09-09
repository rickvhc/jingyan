import SwiftUI

struct ResourceMarkdownBlock {
    enum Kind: Equatable {
        case heading(Int)
        case paragraph
        case unorderedList
        case orderedList
        case quote
        case code
        case separator
    }

    let kind: Kind
    let content: AttributedString?
    let items: [AttributedString]
    let plainText: String
    let language: String?

    init(
        kind: Kind,
        content: AttributedString? = nil,
        items: [AttributedString] = [],
        plainText: String = "",
        language: String? = nil
    ) {
        self.kind = kind
        self.content = content
        self.items = items
        self.plainText = plainText
        self.language = language
    }
}

extension AttributedString {
    var plainText: String {
        String(characters)
    }
}

enum ResourceMarkdownRenderer {
    static func displayBlocks(
        from markdown: String,
        title: String
    ) -> [ResourceMarkdownBlock] {
        let rendered = blocks(from: markdown)
        guard let first = rendered.first,
              first.kind == .heading(1),
              first.plainText.localizedCaseInsensitiveCompare(title) == .orderedSame else {
            return rendered
        }
        return Array(rendered.dropFirst())
    }

    static func blocks(from markdown: String) -> [ResourceMarkdownBlock] {
        let lines = markdown.components(separatedBy: .newlines)
        var blocks: [ResourceMarkdownBlock] = []
        var index = 0

        while index < lines.count {
            let line = lines[index]
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                index += 1
                continue
            }
            if codeFence(line) {
                blocks.append(codeBlock(lines: lines, index: &index))
                continue
            }
            if let heading = heading(line) {
                let content = inline(heading.text)
                blocks.append(
                    ResourceMarkdownBlock(
                        kind: .heading(heading.level),
                        content: content,
                        plainText: content.plainText
                    )
                )
                index += 1
                continue
            }
            if separator(line) {
                blocks.append(ResourceMarkdownBlock(kind: .separator))
                index += 1
                continue
            }
            if quote(line) != nil {
                blocks.append(quoteBlock(lines: lines, index: &index))
                continue
            }
            if unorderedItem(line) != nil {
                blocks.append(listBlock(lines: lines, index: &index, ordered: false))
                continue
            }
            if orderedItem(line) != nil {
                blocks.append(listBlock(lines: lines, index: &index, ordered: true))
                continue
            }
            blocks.append(paragraphBlock(lines: lines, index: &index))
        }
        return blocks
    }

    private static func codeBlock(
        lines: [String],
        index: inout Int
    ) -> ResourceMarkdownBlock {
        let language = codeFenceLanguage(lines[index])
        index += 1
        var codeLines: [String] = []
        while index < lines.count, !codeFence(lines[index]) {
            codeLines.append(lines[index])
            index += 1
        }
        if index < lines.count {
            index += 1
        }
        return ResourceMarkdownBlock(
            kind: .code,
            plainText: codeLines.joined(separator: "\n"),
            language: language
        )
    }

    private static func quoteBlock(
        lines: [String],
        index: inout Int
    ) -> ResourceMarkdownBlock {
        var parts: [String] = []
        while index < lines.count, let value = quote(lines[index]) {
            parts.append(value)
            index += 1
        }
        let text = parts.joined(separator: " ")
        let content = inline(text)
        return ResourceMarkdownBlock(
            kind: .quote,
            content: content,
            plainText: content.plainText
        )
    }

    private static func listBlock(
        lines: [String],
        index: inout Int,
        ordered: Bool
    ) -> ResourceMarkdownBlock {
        var items: [AttributedString] = []
        while index < lines.count {
            let value = ordered ? orderedItem(lines[index]) : unorderedItem(lines[index])
            guard let value else { break }
            items.append(inline(value))
            index += 1
        }
        return ResourceMarkdownBlock(
            kind: ordered ? .orderedList : .unorderedList,
            items: items
        )
    }

    private static func paragraphBlock(
        lines: [String],
        index: inout Int
    ) -> ResourceMarkdownBlock {
        var parts: [String] = []
        while index < lines.count {
            let line = lines[index]
            if line.trimmingCharacters(in: .whitespaces).isEmpty || startsBlock(line) {
                break
            }
            parts.append(line.trimmingCharacters(in: .whitespaces))
            index += 1
        }
        let text = parts.joined(separator: " ")
        let content = inline(text)
        return ResourceMarkdownBlock(
            kind: .paragraph,
            content: content,
            plainText: content.plainText
        )
    }

    private static func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        return (try? AttributedString(markdown: text, options: options))
            ?? AttributedString(text)
    }

    private static func startsBlock(_ line: String) -> Bool {
        codeFence(line)
            || heading(line) != nil
            || separator(line)
            || quote(line) != nil
            || unorderedItem(line) != nil
            || orderedItem(line) != nil
    }

    private static func codeFence(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).hasPrefix("```")
    }

    private static func codeFenceLanguage(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("```") else { return nil }
        let language = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces)
        return language.isEmpty ? nil : language
    }

    private static func heading(_ line: String) -> (level: Int, text: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let level = trimmed.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(level) else { return nil }
        let markerEnd = trimmed.index(trimmed.startIndex, offsetBy: level)
        guard markerEnd < trimmed.endIndex, trimmed[markerEnd] == " " else { return nil }
        let text = trimmed[trimmed.index(after: markerEnd)...]
            .trimmingCharacters(in: .whitespaces)
        return (level, text)
    }

    private static func separator(_ line: String) -> Bool {
        ["---", "***", "___"].contains(line.trimmingCharacters(in: .whitespaces))
    }

    private static func quote(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix(">") else { return nil }
        return String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
    }

    private static func unorderedItem(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        for marker in ["- ", "* ", "+ "] where trimmed.hasPrefix(marker) {
            return String(trimmed.dropFirst(marker.count))
        }
        return nil
    }

    private static func orderedItem(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let marker = trimmed.firstIndex(of: "."),
              marker > trimmed.startIndex,
              trimmed[..<marker].allSatisfy(\.isNumber) else {
            return nil
        }
        let valueStart = trimmed.index(after: marker)
        guard valueStart < trimmed.endIndex, trimmed[valueStart] == " " else { return nil }
        return String(trimmed[trimmed.index(after: valueStart)...])
    }
}
