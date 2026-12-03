import AppKit
import SwiftUI

struct ResourceMarkdownView: NSViewRepresentable {
    let markdown: String
    let title: String
    var linksEnabled = true

    func makeNSView(context: Context) -> ResourceMarkdownScrollView {
        ResourceMarkdownScrollView(linksEnabled: linksEnabled)
    }

    func updateNSView(_ scrollView: ResourceMarkdownScrollView, context: Context) {
        scrollView.update(markdown: markdown, title: title)
    }
}

final class ResourceMarkdownScrollView: NSScrollView {
    private enum Metrics {
        static let horizontalInset: CGFloat = 28
        static let verticalInset: CGFloat = 24
        static let maximumContentWidth: CGFloat = 760
    }

    private let resourceTextView: NSTextView
    private let linksEnabled: Bool
    private var currentMarkdown: String?
    private var currentTitle: String?
    private var contentRevision = 0
    private var appliedContentRevision = -1
    private var appliedViewportSize = NSSize(width: -1, height: -1)

    init(linksEnabled: Bool = true) {
        self.linksEnabled = linksEnabled
        let textStorage = NSTextStorage()
        let layoutManager = ResourceMarkdownLayoutManager()
        let textContainer = NSTextContainer(
            containerSize: NSSize(
                width: Metrics.maximumContentWidth,
                height: .greatestFiniteMagnitude
            )
        )
        textStorage.addLayoutManager(layoutManager)
        layoutManager.addTextContainer(textContainer)
        resourceTextView = NSTextView(frame: .zero, textContainer: textContainer)

        super.init(frame: .zero)

        drawsBackground = false
        borderType = .noBorder
        hasHorizontalScroller = false
        hasVerticalScroller = true
        autohidesScrollers = true

        resourceTextView.drawsBackground = false
        resourceTextView.isEditable = false
        resourceTextView.isSelectable = true
        resourceTextView.isRichText = true
        resourceTextView.importsGraphics = false
        if !linksEnabled { resourceTextView.isAutomaticLinkDetectionEnabled = false }
        resourceTextView.allowsUndo = false
        resourceTextView.usesFindPanel = true
        resourceTextView.isHorizontallyResizable = false
        resourceTextView.isVerticallyResizable = true
        resourceTextView.autoresizingMask = [.width]
        resourceTextView.minSize = .zero
        resourceTextView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        resourceTextView.textContainer?.lineFragmentPadding = 0
        resourceTextView.textContainer?.widthTracksTextView = false
        documentView = resourceTextView
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(markdown: String, title: String) {
        guard markdown != currentMarkdown || title != currentTitle else { return }
        currentMarkdown = markdown
        currentTitle = title
        contentRevision &+= 1
        resourceTextView.textStorage?.setAttributedString(
            ResourceMarkdownAttributedRenderer.document(
                from: markdown,
                title: title,
                linksEnabled: linksEnabled
            )
        )
        resourceTextView.setSelectedRange(NSRange(location: 0, length: 0))
        layoutDocument()
    }

    override func layout() {
        super.layout()
        layoutDocument()
    }

    private func layoutDocument() {
        guard let textContainer = resourceTextView.textContainer,
              let layoutManager = resourceTextView.layoutManager else {
            return
        }
        let viewport = contentView.bounds.size
        guard viewport.width > 0 else { return }
        guard viewport != appliedViewportSize
                || contentRevision != appliedContentRevision else {
            return
        }

        let horizontalInset = max(
            Metrics.horizontalInset,
            (viewport.width - Metrics.maximumContentWidth) / 2
        )
        let contentWidth = max(1, viewport.width - horizontalInset * 2)
        let textContainerInset = NSSize(
            width: horizontalInset,
            height: Metrics.verticalInset
        )
        if resourceTextView.textContainerInset != textContainerInset {
            resourceTextView.textContainerInset = textContainerInset
        }
        let textContainerSize = NSSize(
            width: contentWidth,
            height: .greatestFiniteMagnitude
        )
        if textContainer.containerSize != textContainerSize {
            textContainer.containerSize = textContainerSize
        }
        layoutManager.ensureLayout(for: textContainer)
        let contentHeight = ceil(
            layoutManager.usedRect(for: textContainer).height
                + Metrics.verticalInset * 2
        )
        let documentFrame = NSRect(
            origin: .zero,
            size: NSSize(
                width: viewport.width,
                height: max(viewport.height, contentHeight)
            )
        )
        appliedViewportSize = viewport
        appliedContentRevision = contentRevision
        if resourceTextView.frame != documentFrame {
            resourceTextView.frame = documentFrame
        }
    }
}

final class ResourceMarkdownLayoutManager: NSLayoutManager {
    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        drawMarkdownDecorations(forGlyphRange: glyphsToShow, at: origin)
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
    }

    private func drawMarkdownDecorations(
        forGlyphRange glyphsToShow: NSRange,
        at origin: NSPoint
    ) {
        guard let textStorage,
              let textContainer = textContainers.first,
              textStorage.length > 0 else {
            return
        }
        let characterRange = self.characterRange(
            forGlyphRange: glyphsToShow,
            actualGlyphRange: nil
        )
        textStorage.enumerateAttribute(
            .resourceMarkdownDecoration,
            in: NSRange(location: 0, length: textStorage.length)
        ) { value, decoratedRange, _ in
            guard NSIntersectionRange(characterRange, decoratedRange).length > 0,
                  let rawValue = value as? String,
                  let decoration = ResourceMarkdownDecoration(rawValue: rawValue) else {
                return
            }
            let glyphRange = self.glyphRange(
                forCharacterRange: decoratedRange,
                actualCharacterRange: nil
            )
            let glyphBounds = self.boundingRect(
                forGlyphRange: glyphRange,
                in: textContainer
            )
            self.draw(
                decoration,
                glyphBounds: glyphBounds,
                textContainer: textContainer,
                origin: origin
            )
        }
    }

    private func draw(
        _ decoration: ResourceMarkdownDecoration,
        glyphBounds: NSRect,
        textContainer: NSTextContainer,
        origin: NSPoint
    ) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }

        switch decoration {
        case .code:
            let rect = NSRect(
                x: origin.x,
                y: origin.y + glyphBounds.minY - 8,
                width: textContainer.containerSize.width,
                height: glyphBounds.height + 16
            )
            NSColor.quaternaryLabelColor.withAlphaComponent(0.10).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10).fill()
        case .quote:
            let rect = NSRect(
                x: origin.x + 2,
                y: origin.y + glyphBounds.minY,
                width: 4,
                height: max(1, glyphBounds.height)
            )
            NSColor.systemOrange.withAlphaComponent(0.72).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2).fill()
        case .separator:
            let y = origin.y + glyphBounds.midY
            let path = NSBezierPath()
            path.move(to: NSPoint(x: origin.x, y: y))
            path.line(
                to: NSPoint(
                    x: origin.x + textContainer.containerSize.width,
                    y: y
                )
            )
            path.lineWidth = 1
            NSColor.separatorColor.withAlphaComponent(0.55).setStroke()
            path.stroke()
        }
    }
}

private enum ResourceMarkdownDecoration: String {
    case code
    case quote
    case separator
}

private extension NSAttributedString.Key {
    static let resourceMarkdownDecoration = NSAttributedString.Key(
        "dev.jingyan.markdown-decoration"
    )
}

enum ResourceMarkdownAttributedRenderer {
    static func document(from markdown: String, title: String, linksEnabled: Bool = true) -> NSAttributedString {
        let blocks = ResourceMarkdownRenderer.displayBlocks(from: markdown, title: title)
        let result = NSMutableAttributedString()

        for (index, block) in blocks.enumerated() {
            if index > 0 {
                result.append(
                    NSAttributedString(
                        string: "\n\n",
                        attributes: baseAttributes(font: bodyFont())
                    )
                )
            }
            result.append(attributedBlock(block))
        }
        if !linksEnabled {
            let range = NSRange(location: 0, length: result.length)
            var linkRanges: [NSRange] = []
            result.enumerateAttribute(.link, in: range) { value, linkRange, _ in
                if value != nil { linkRanges.append(linkRange) }
            }
            for linkRange in linkRanges {
                result.removeAttribute(.link, range: linkRange)
                result.addAttribute(.foregroundColor, value: NSColor.labelColor, range: linkRange)
            }
        }
        return result
    }

    private static func attributedBlock(_ block: ResourceMarkdownBlock) -> NSAttributedString {
        switch block.kind {
        case .heading(let level):
            return inline(
                block.content ?? AttributedString(),
                baseFont: headingFont(level),
                color: .labelColor,
                paragraphStyle: paragraphStyle(lineSpacing: 2)
            )
        case .paragraph:
            return inline(
                block.content ?? AttributedString(),
                baseFont: bodyFont(),
                color: .labelColor,
                paragraphStyle: paragraphStyle(lineSpacing: 4)
            )
        case .unorderedList, .orderedList:
            return attributedList(block)
        case .quote:
            return attributedQuote(block)
        case .code:
            return attributedCode(block)
        case .separator:
            return NSAttributedString(
                string: "\n",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11, weight: .light),
                    .foregroundColor: NSColor.separatorColor,
                    .paragraphStyle: paragraphStyle(lineSpacing: 0),
                    .resourceMarkdownDecoration: ResourceMarkdownDecoration.separator.rawValue,
                ]
            )
        }
    }

    private static func attributedList(_ block: ResourceMarkdownBlock) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let style = paragraphStyle(lineSpacing: 3)
        style.headIndent = 24
        style.firstLineHeadIndent = 0
        style.defaultTabInterval = 24
        style.tabStops = [NSTextTab(textAlignment: .left, location: 24)]

        for (index, item) in block.items.enumerated() {
            if index > 0 {
                result.append(NSAttributedString(string: "\n"))
            }
            let marker = block.kind == .orderedList ? "\(index + 1)." : "•"
            result.append(
                NSAttributedString(
                    string: marker + "\t",
                    attributes: [
                        .font: bodyFont(),
                        .foregroundColor: NSColor.secondaryLabelColor,
                        .paragraphStyle: style,
                    ]
                )
            )
            result.append(
                inline(
                    item,
                    baseFont: bodyFont(),
                    color: .labelColor,
                    paragraphStyle: style
                )
            )
        }
        return result
    }

    private static func attributedQuote(_ block: ResourceMarkdownBlock) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let style = paragraphStyle(lineSpacing: 4)
        style.headIndent = 18
        style.firstLineHeadIndent = 18
        let italicFont = font(bodyFont(), bold: false, italic: true)
        result.append(
            inline(
                block.content ?? AttributedString(),
                baseFont: italicFont,
                color: .secondaryLabelColor,
                paragraphStyle: style
            )
        )
        result.addAttribute(
            .resourceMarkdownDecoration,
            value: ResourceMarkdownDecoration.quote.rawValue,
            range: NSRange(location: 0, length: result.length)
        )
        return result
    }

    private static func attributedCode(_ block: ResourceMarkdownBlock) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let style = paragraphStyle(lineSpacing: 2)
        style.headIndent = 12
        style.firstLineHeadIndent = 12
        style.tailIndent = -12
        if let language = block.language {
            result.append(
                NSAttributedString(
                    string: language.uppercased() + "\n",
                    attributes: [
                        .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold),
                        .foregroundColor: NSColor.secondaryLabelColor,
                        .paragraphStyle: style,
                    ]
                )
            )
        }

        let codeStart = result.length
        result.append(
            NSAttributedString(
                string: block.plainText,
                attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
                    .foregroundColor: NSColor.labelColor,
                    .paragraphStyle: style,
                ]
            )
        )
        for token in CodeSyntaxHighlighter.tokens(
            in: block.plainText,
            language: block.language
        ) {
            result.addAttribute(
                .foregroundColor,
                value: syntaxColor(token.role),
                range: NSRange(
                    location: codeStart + token.range.location,
                    length: token.range.length
                )
            )
        }
        result.addAttribute(
            .resourceMarkdownDecoration,
            value: ResourceMarkdownDecoration.code.rawValue,
            range: NSRange(location: 0, length: result.length)
        )
        return result
    }

    private static func inline(
        _ content: AttributedString,
        baseFont: NSFont,
        color: NSColor,
        paragraphStyle: NSParagraphStyle
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()

        for run in content.runs {
            let text = String(content[run.range].characters)
            let intent = run.inlinePresentationIntent
            let code = intent?.contains(.code) == true
            let bold = intent?.contains(.stronglyEmphasized) == true
            let italic = intent?.contains(.emphasized) == true
            let startingFont = code
                ? NSFont.monospacedSystemFont(
                    ofSize: max(10, baseFont.pointSize - 1),
                    weight: .regular
                )
                : baseFont
            var attributes = baseAttributes(
                font: font(startingFont, bold: bold, italic: italic),
                color: color,
                paragraphStyle: paragraphStyle
            )
            if code {
                attributes[.backgroundColor] = NSColor.controlBackgroundColor
            }
            if intent?.contains(.strikethrough) == true {
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            }
            if let link = run.link {
                attributes[.link] = link
                attributes[.foregroundColor] = NSColor.linkColor
                attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            result.append(NSAttributedString(string: text, attributes: attributes))
        }
        return result
    }

    private static func baseAttributes(
        font: NSFont,
        color: NSColor = .labelColor,
        paragraphStyle: NSParagraphStyle = paragraphStyle(lineSpacing: 4)
    ) -> [NSAttributedString.Key: Any] {
        [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraphStyle,
        ]
    }

    private static func paragraphStyle(lineSpacing: CGFloat) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        style.lineBreakMode = .byWordWrapping
        return style
    }

    private static func bodyFont() -> NSFont {
        NSFont.systemFont(ofSize: NSFont.systemFontSize)
    }

    private static func headingFont(_ level: Int) -> NSFont {
        switch level {
        case 1:
            return NSFont.systemFont(ofSize: 28, weight: .bold)
        case 2:
            return NSFont.systemFont(ofSize: 22, weight: .bold)
        case 3:
            return NSFont.systemFont(ofSize: 18, weight: .semibold)
        default:
            return NSFont.systemFont(ofSize: 15, weight: .semibold)
        }
    }

    private static func font(_ base: NSFont, bold: Bool, italic: Bool) -> NSFont {
        var traits: NSFontTraitMask = []
        if bold {
            traits.insert(.boldFontMask)
        }
        if italic {
            traits.insert(.italicFontMask)
        }
        guard !traits.isEmpty else { return base }
        return NSFontManager.shared.convert(base, toHaveTrait: traits)
    }

    private static func syntaxColor(_ role: CodeSyntaxRole) -> NSColor {
        switch role {
        case .keyword:
            return .systemPurple
        case .type:
            return .systemTeal
        case .string:
            return .systemRed
        case .number:
            return .systemBlue
        case .comment:
            return .systemGreen
        }
    }
}
