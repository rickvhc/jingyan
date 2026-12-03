import AppKit
import SwiftUI
import XCTest
@testable import JingyanInstallerApp

final class ResourceMarkdownRendererTests: XCTestCase {
    func testExternalPreviewUsesStyledTextWithoutActiveLinksOrAttachments() {
        let body = "# Heading\n\n[Follow](https://example.invalid/)\n\n![Image](https://example.invalid/a.png)"
        let rendered = ResourceMarkdownAttributedRenderer.document(from: body, title: "Package", linksEnabled: false)
        XCTAssertTrue(rendered.string.contains("Heading"))
        XCTAssertFalse(rendered.string.contains("# Heading"))
        let fullRange = NSRange(location: 0, length: rendered.length)
        rendered.enumerateAttributes(in: fullRange) { attributes, _, _ in
            XCTAssertNil(attributes[.link])
            XCTAssertNil(attributes[.attachment])
        }
    }

    func testParserProducesStyledBlocksWithoutMarkdownMarkers() throws {
        let markdown = """
        # Heading

        Use **bold** and `code`.

        - First
        - Second

        ```swift
        let answer = 42
        ```
        """

        let blocks = ResourceMarkdownRenderer.blocks(from: markdown)

        XCTAssertEqual(blocks.map(\.kind), [.heading(1), .paragraph, .unorderedList, .code])
        XCTAssertEqual(blocks[0].plainText, "Heading")
        XCTAssertEqual(blocks[1].plainText, "Use bold and code.")
        XCTAssertEqual(blocks[2].items.map(\.plainText), ["First", "Second"])
        XCTAssertEqual(blocks[3].plainText, "let answer = 42")
        XCTAssertEqual(blocks[3].language, "swift")
    }

    func testParserSupportsOrderedListsQuotesAndSeparators() throws {
        let markdown = """
        1. First
        2. Second

        > A useful note

        ---
        """

        let blocks = ResourceMarkdownRenderer.blocks(from: markdown)

        XCTAssertEqual(blocks.map(\.kind), [.orderedList, .quote, .separator])
        XCTAssertEqual(blocks[0].items.map(\.plainText), ["First", "Second"])
        XCTAssertEqual(blocks[1].plainText, "A useful note")
    }

    func testDisplayBlocksRemoveARepeatedLeadingTitle() throws {
        let blocks = ResourceMarkdownRenderer.displayBlocks(
            from: "# Resource title\n\nBody text.",
            title: "Resource title"
        )

        XCTAssertEqual(blocks.map(\.kind), [.paragraph])
        XCTAssertEqual(blocks.first?.plainText, "Body text.")
    }

    func testAttributedRendererTagsDecorationsWithoutAddingCopyMarkers() throws {
        let markdown = """
        # Resource title

        > A useful note

        ---

        ```swift
        let answer = 42
        ```
        """
        let rendered = ResourceMarkdownAttributedRenderer.document(
            from: markdown,
            title: "Resource title"
        )
        let decoration = NSAttributedString.Key("dev.jingyan.markdown-decoration")
        let contents = rendered.string as NSString
        let quoteRange = contents.range(of: "A useful note")
        let codeRange = contents.range(of: "let answer = 42")

        XCTAssertFalse(rendered.string.contains("▎"))
        XCTAssertFalse(rendered.string.contains("─"))
        XCTAssertEqual(
            rendered.attribute(decoration, at: quoteRange.location, effectiveRange: nil) as? String,
            "quote"
        )
        XCTAssertEqual(
            rendered.attribute(decoration, at: codeRange.location, effectiveRange: nil) as? String,
            "code"
        )
        var separatorFound = false
        rendered.enumerateAttribute(
            decoration,
            in: NSRange(location: 0, length: rendered.length)
        ) { value, _, _ in
            separatorFound = separatorFound || value as? String == "separator"
        }
        XCTAssertTrue(separatorFound)
    }

    func testSwiftCodeHighlighterClassifiesCommonSyntax() throws {
        let code = "let answer: Int = 42 // result\nprint(\"done\")"

        let tokens = CodeSyntaxHighlighter.tokens(in: code, language: "swift")

        XCTAssertEqual(role(for: "let", in: code, tokens: tokens), .keyword)
        XCTAssertEqual(role(for: "Int", in: code, tokens: tokens), .type)
        XCTAssertEqual(role(for: "42", in: code, tokens: tokens), .number)
        XCTAssertEqual(role(for: "// result", in: code, tokens: tokens), .comment)
        XCTAssertEqual(role(for: "\"done\"", in: code, tokens: tokens), .string)
    }

    func testPythonCodeHighlighterUsesHashCommentsAndLanguageAlias() throws {
        let code = "def render(value):\n    return f\"{value}\"  # result"

        let tokens = CodeSyntaxHighlighter.tokens(in: code, language: "py")

        XCTAssertEqual(role(for: "def", in: code, tokens: tokens), .keyword)
        XCTAssertEqual(role(for: "return", in: code, tokens: tokens), .keyword)
        XCTAssertEqual(role(for: "# result", in: code, tokens: tokens), .comment)
    }

    @MainActor
    func testMarkdownBodyUsesOneReadOnlyTextViewForCrossParagraphSelection() throws {
        let markdown = """
        # Resource title

        First paragraph with **bold** text.

        Second paragraph with `inline code`.

        ```swift
        let answer = 42
        ```
        """
        let size = NSSize(width: 560, height: 420)
        let host = NSHostingView(
            rootView: ResourceMarkdownView(
                markdown: markdown,
                title: "Resource title"
            )
            .frame(width: size.width, height: size.height)
        )
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: host.bounds,
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()

        let textViews = descendants(of: host).compactMap { $0 as? NSTextView }
        let textView = try XCTUnwrap(textViews.first)
        XCTAssertEqual(textViews.count, 1)
        XCTAssertTrue(textView.isSelectable)
        XCTAssertFalse(textView.isEditable)

        let contents = textView.string as NSString
        let first = contents.range(of: "First paragraph")
        let second = contents.range(of: "Second paragraph")
        XCTAssertNotEqual(first.location, NSNotFound)
        XCTAssertNotEqual(second.location, NSNotFound)
        let selection = NSRange(
            location: first.location,
            length: NSMaxRange(second) - first.location
        )
        textView.setSelectedRange(selection)

        XCTAssertEqual(textView.selectedRange(), selection)
        let selectedText = contents.substring(with: selection)
        XCTAssertTrue(selectedText.contains("\n"))

        let pasteboard = NSPasteboard(name: .init("jingyan-tests-\(UUID().uuidString)"))
        pasteboard.clearContents()
        let plainTextType = try XCTUnwrap(
            textView.writablePasteboardTypes.first { type in
                type == .string || type.rawValue == "NSStringPboardType"
            }
        )
        XCTAssertTrue(
            textView.writeSelection(
                to: pasteboard,
                types: textView.writablePasteboardTypes
            )
        )
        XCTAssertEqual(pasteboard.string(forType: plainTextType), selectedText)
        window.orderOut(nil)
    }

    private func role(
        for fragment: String,
        in code: String,
        tokens: [CodeSyntaxToken]
    ) -> CodeSyntaxRole? {
        let range = (code as NSString).range(of: fragment)
        return tokens.first { $0.range == range }?.role
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
}
