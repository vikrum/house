import AppKit
import Markdown

struct Section {
    let title: String
    let level: Int
    let offset: Int

    static func slug(_ title: String) -> String {
        String(title.lowercased().filter {
            $0.isLetter || $0.isNumber || " -_".contains($0)
        }).replacingOccurrences(of: " ", with: "-")
    }
}

struct Page {
    let text: NSAttributedString
    let sections: [Section]
}

// Each render owns its storage until it hands the finished page to the reader.
final class Renderer {
    private let output = NSMutableAttributedString()
    private var sections: [Section] = []
    private let size: CGFloat
    private let base: URL?
    private let accent = NSColor.systemTeal
    private var fonts: [Face: NSFont] = [:]

    init(size: CGFloat, file: URL?) {
        self.size = size
        base = file
    }

    func render(_ source: String) throws -> Page {
        try Task.checkCancellation()
        let document = Document(parsing: source)
        output.beginEditing()
        for node in document.children {
            try Task.checkCancellation()
            block(node)
        }
        output.endEditing()
        return Page(text: output, sections: sections)
    }

    private struct Face: Hashable {
        var level = 0
        var bold = false
        var italic = false
        var code = false
    }

    private func font(_ face: Face) -> NSFont {
        if let cached = fonts[face] { return cached }
        let scale: [CGFloat] = [1, 2, 1.48, 1.23, 1.1, 1, 0.95]
        let points = size * scale[face.level]
        let weight: NSFont.Weight = face.bold || face.level == 1 ? .bold :
            (face.level > 0 ? .semibold : .regular)
        var result = face.code
            ? NSFont.monospacedSystemFont(ofSize: points * 0.88, weight: weight)
            : NSFont.systemFont(ofSize: points, weight: weight)
        if face.italic, let descriptor = result.fontDescriptor.withSymbolicTraits(.italic) as NSFontDescriptor? {
            result = NSFont(descriptor: descriptor, size: result.pointSize) ?? result
        }
        fonts[face] = result
        return result
    }

    private struct Style {
        var face = Face()
        var color = NSColor.labelColor
        var strike = false
        var link: URL?
    }

    private func append(_ string: String, _ style: Style) {
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font(style.face), .foregroundColor: style.color
        ]
        if style.face.code { attrs[.backgroundColor] = NSColor.quaternaryLabelColor.withAlphaComponent(0.08) }
        if style.strike { attrs[.strikethroughStyle] = 1 }
        if let link = style.link { attrs[.link] = link }
        output.append(NSAttributedString(string: string, attributes: attrs))
    }

    private func inline(_ node: Markup, _ inherited: Style) {
        var style = inherited
        switch node {
        case let text as Markdown.Text: return append(text.string, style)
        case is SoftBreak: return append(" ", style)
        case is LineBreak: return append("\u{2028}", style)
        case is Strong: style.face.bold = true
        case is Emphasis: style.face.italic = true
        case is Strikethrough: style.strike = true
        case let code as InlineCode:
            style.face.code = true
            return append(code.code, style)
        case let link as Markdown.Link:
            if let destination = link.destination {
                style.link = URL(string: destination, relativeTo: base)
            }
        case let image as Markdown.Image:
            style.color = .secondaryLabelColor
            return append("▧  " + (image.plainText.isEmpty ? "Image" : image.plainText), style)
        case let html as InlineHTML:
            if html.rawHTML.lowercased().hasPrefix("<br") { append("\u{2028}", style) }
            return
        default: break
        }
        for child in node.children { inline(child, style) }
    }

    private func block(_ node: Markup, depth: Int = 0, quote: Bool = false, marker: String = "") {
        if Task.isCancelled { return }
        switch node {
        case is OrderedList, is UnorderedList:
            let first = (node as? OrderedList)?.startIndex
            for (index, item) in node.children.enumerated() {
                var bullet = first.map { "\($0 + UInt(index))." } ?? "•"
                if let box = (item as? ListItem)?.checkbox { bullet = box == .checked ? "☑" : "☐" }
                for (position, child) in item.children.enumerated() {
                    block(child, depth: depth + 1, quote: quote, marker: position == 0 ? bullet : "")
                }
            }
            return
        case is BlockQuote, is Table, is Table.Body:
            for child in node.children {
                block(child, depth: depth, quote: quote || node is BlockQuote)
            }
            return
        default: break
        }

        let start = output.length
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = size * 0.27
        paragraph.paragraphSpacing = size * (depth > 0 ? 0.35 : 0.8)
        paragraph.headIndent = CGFloat(depth) * size * 2 + (quote ? size * 1.4 : 0)
        paragraph.firstLineHeadIndent = paragraph.headIndent
        var style = Style()
        if quote {
            style.color = .secondaryLabelColor
            style.face.italic = true
        }
        if !marker.isEmpty || quote {
            paragraph.firstLineHeadIndent -= size * (marker.isEmpty ? 1.4 : 2)
            paragraph.tabStops = [NSTextTab(textAlignment: .left, location: paragraph.headIndent)]
            append((marker.isEmpty ? "┃" : marker) + "\t", Style(color: accent))
        }
        switch node {
        case let heading as Heading:
            style.face.level = heading.level
            paragraph.paragraphSpacingBefore = start == 0 ? 0 : size * 0.85
            paragraph.paragraphSpacing = size * 0.5
            sections.append(Section(title: heading.plainText, level: heading.level, offset: start))
            inline(heading, style)
        case let code as CodeBlock:
            style.face.code = true
            let value = code.code.hasSuffix("\n") ? String(code.code.dropLast()) : code.code
            append(value.replacingOccurrences(of: "\n", with: "\u{2028}"), style)
        case let html as HTMLBlock:
            style.face.code = true
            append(html.rawHTML, style)
        case is ThematicBreak:
            paragraph.alignment = .center
            append("—   •   —", Style(color: .tertiaryLabelColor))
        case is Table.Head, is Table.Row:
            style.face.bold = node is Table.Head
            paragraph.paragraphSpacing = size * 0.35
            paragraph.tabStops = []
            paragraph.defaultTabInterval = size * 9
            for (index, cell) in node.children.enumerated() {
                if index > 0 { append("\t", style) }
                inline(cell, style)
            }
        default: inline(node, style)
        }
        append("\n", Style())
        output.addAttribute(.paragraphStyle, value: paragraph,
                            range: NSRange(location: start, length: output.length - start))
    }
}
