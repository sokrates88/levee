import SwiftUI
import UIKit
import MarkdownCore

/// Maps scanner tokens onto `NSAttributedString` attributes.
///
/// Two kinds of change and nothing else:
///  1. styling a span (font, colour, background, paragraph style), and
///  2. collapsing a marker range (transparent, near-zero size) when markers
///     are hidden.
enum MarkdownRenderer {

    /// Attributes need a `UIColor`. A SwiftUI `Color` reaches CoreText as an
    /// opaque `__SwiftValue` and crashes the layout when it is asked for a
    /// `CGColor`, so every palette colour is converted here, once.
    private static func color(_ color: Color) -> UIColor { UIColor(color) }

    static func baseAttributes(palette: LeveePalette) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = LeveeMetrics.bodyLineHeight
        // The source already separates blocks with a blank line; adding
        // spacing on top of it is what made the page look airy.
        paragraph.paragraphSpacing = 0
        return [
            .font: UIFont.systemFont(ofSize: 16),
            .foregroundColor: color(palette.text),
            .paragraphStyle: paragraph
        ]
    }

    static func apply(document: ScannedDocument,
                      to storage: NSTextStorage,
                      range: NSRange,
                      caret: Int,
                      hideActiveLineMarkers: Bool,
                      palette: LeveePalette,
                      imageProvider: ((String) -> UIImage?)? = nil,
                      maxImageWidth: CGFloat = 300) {
        guard storage.length > 0, range.length <= storage.length else { return }

        storage.setAttributes(baseAttributes(palette: palette), range: range)

        // Tables last-but-one: cells are stretched to their column until the
        // pipes line up, so the table reads as a grid while every cell is still
        // ordinary, editable text.
        renderTables(document: document, storage: storage, palette: palette,
                     available: max(maxImageWidth, 160))

        // Block styling first: a heading sets the paragraph's font, its
        // content span then overrides size only.
        for token in document.tokens {
            guard token.range.length > 0,
                  NSMaxRange(token.range) <= storage.length else { continue }
            attributes(for: token.kind,
                       palette: palette).forEach { storage.addAttribute($0.key, value: $0.value, range: token.range) }

            // A wikilink has to be tappable, so it carries a URL the text view
            // delegate turns back into a note. The URL is derived from the
            // visible text, never stored next to it.
            if case .wikilink = token.kind, let url = wikilinkURL(in: storage.string, range: token.range) {
                storage.addAttribute(.link, value: url, range: token.range)
            }

            // An embed shows the picture instead of its syntax. The characters
            // stay in the buffer (saving is untouched); they are collapsed the
            // same way hidden markers are.
            if case let .image(_, source, width) = token.kind,
               let image = imageProvider?(source), image.size.width > 0 {
                let displayWidth = width.map { CGFloat($0) } ?? min(image.size.width, maxImageWidth)
                let scale = displayWidth / image.size.width
                let attachment = NSTextAttachment(image: image)
                attachment.bounds = CGRect(x: 0, y: 0,
                                           width: displayWidth,
                                           height: image.size.height * scale)
                storage.addAttribute(.attachment, value: attachment,
                                     range: NSRange(location: token.range.location, length: 1))
                storage.addAttribute(.font, value: UIFont.systemFont(ofSize: 0.1), range: token.range)
                storage.addAttribute(.foregroundColor, value: UIColor.clear, range: token.range)
                storage.addAttribute(.kern, value: 0,
                                     range: NSRange(location: token.range.location, length: 1))
                if token.range.length > 1 {
                    let rest = NSRange(location: token.range.location + 1,
                                       length: token.range.length - 1)
                    storage.addAttribute(.kern, value: -CGFloat(rest.length) * 0.1, range: rest)
                }
            }
        }

        // The `|---|` row is pure syntax. It disappears unless the caret is in
        // it with markers revealed, which is the moment it can be edited.
        for line in document.lines where line.kind == .tableDelimiter {
            // The whole line, pipes included — hiding only its content left a
            // lonely `|` behind on its own row.
            let content = line.range
            guard content.length > 0, NSMaxRange(content) <= storage.length else { continue }
            let editing = !hideActiveLineMarkers
                && caret >= line.range.location
                && caret <= NSMaxRange(line.range)
            if editing { continue }
            storage.addAttribute(.foregroundColor, value: UIColor.clear, range: content)
            storage.addAttribute(.font, value: UIFont.systemFont(ofSize: 0.1), range: content)
            storage.addAttribute(.kern, value: -CGFloat(content.length) * 0.1, range: content)
        }

        let hidden = MarkerVisibility.hiddenRanges(in: document,
                                                  caret: caret,
                                                  hideActiveLineMarkers: hideActiveLineMarkers)
        for marker in hidden where NSMaxRange(marker) <= storage.length {
            storage.addAttribute(.foregroundColor, value: UIColor.clear, range: marker)
            storage.addAttribute(.font, value: UIFont.systemFont(ofSize: 0.1), range: marker)
            var kern: CGFloat = 0
            storage.enumerateAttribute(.kern, in: marker, options: []) { value, _, _ in
                if let value = value as? CGFloat { kern = value }
            }
            storage.addAttribute(.kern, value: kern - CGFloat(marker.length) * 0.1, range: marker)
        }
    }

    /// Draws every table as a grid by stretching its cells, never by changing
    /// the text: the widest cell of a column sets that column's width and the
    /// shorter cells are padded with kerning until the pipes line up. A cell is
    /// therefore still editable in place — the next layout pass realigns it.
    /// If even the raw row is wider than the page, the table shrinks its font
    /// instead of wrapping into nonsense.
    private static func renderTables(document: ScannedDocument,
                                     storage: NSTextStorage,
                                     palette: LeveePalette,
                                     available: CGFloat) {
        let lines = document.lines
        var index = 0
        while index < lines.count {
            guard lines[index].kind == .tableHeader else {
                index += 1
                continue
            }
            var rows: [BlockLine] = [lines[index]]
            var cursor = index + 1
            while cursor < lines.count,
                  lines[cursor].kind == .tableRow || lines[cursor].kind == .tableDelimiter {
                if lines[cursor].kind == .tableRow { rows.append(lines[cursor]) }
                cursor += 1
            }
            layout(rows: rows, storage: storage, palette: palette, available: available)
            index = cursor
        }
    }

    private static func layout(rows: [BlockLine],
                               storage: NSTextStorage,
                               palette: LeveePalette,
                               available: CGFloat) {
        var chosen: (size: CGFloat, widths: [CGFloat], raw: CGFloat)?

        for size in [14, 13, 12, 11] as [CGFloat] {
            // The page's own face, not a monospaced one: the columns are aligned
            // with kerning anyway, so the table reads like a table and not like
            // code.
            let regular = UIFont.systemFont(ofSize: size, weight: .regular)
            let bold = UIFont.systemFont(ofSize: size, weight: .semibold)
            var widths: [CGFloat] = []
            // Everything in a row that is not a cell: the pipes and the spaces
            // around them. They stay in the text and take room of their own.
            var other: CGFloat = 0

            for (rowIndex, row) in rows.enumerated() {
                guard NSMaxRange(row.range) <= storage.length else { continue }
                let font = rowIndex == 0 ? bold : regular
                let text = (storage.string as NSString).substring(with: row.range)
                let lineWidth = (text as NSString).size(withAttributes: [.font: font]).width
                var cellSum: CGFloat = 0
                for (column, cell) in TableCells.parse(line: text).enumerated() {
                    let width = (text as NSString).substring(with: cell)
                        .size(withAttributes: [.font: font]).width
                    cellSum += width
                    if widths.count <= column {
                        widths.append(width)
                    } else {
                        widths[column] = max(widths[column], width)
                    }
                }
                other = max(other, max(0, lineWidth - cellSum))
            }

            guard !widths.isEmpty else { return }
            // The width the table has once every cell is stretched to its column.
            let stretched = widths.reduce(0, +) + other
            chosen = (size, widths, stretched)
            // Room for the column padding at this size? Then this is the one.
            // A small margin on top: rounding must never push the closing pipe
            // onto a line of its own.
            let gaps = CGFloat(max(widths.count - 1, 1))
            if stretched + gaps * 4 + 6 <= available { break }
        }

        guard let table = chosen else { return }
        let headerFont = UIFont.systemFont(ofSize: table.size, weight: .semibold)
        let bodyFont = UIFont.systemFont(ofSize: table.size, weight: .regular)
        // No padding after the last column: it would push the closing pipe off
        // the line and wrap it onto a row of its own.
        // Small on purpose: kerning padding is not painted with the header's
        // background, so a wide gap would tear the band into stripes. The pipes
        // and their spaces already keep the columns apart.
        let gaps = CGFloat(max(table.widths.count - 1, 1))
        let gap = min(6, max(1, (available - table.raw - 6) / gaps))

        for (rowIndex, row) in rows.enumerated() {
            guard row.range.length > 0, NSMaxRange(row.range) <= storage.length else { continue }
            let font = rowIndex == 0 ? headerFont : bodyFont
            storage.addAttribute(.font, value: font, range: row.range)
            if rowIndex == 0 {
                storage.addAttribute(.backgroundColor, value: color(palette.field), range: row.range)
            }

            let text = (storage.string as NSString).substring(with: row.range)
            let ns = text as NSString
            var pipe = 0
            while pipe < ns.length {
                if ns.character(at: pipe) == 0x7C {
                    // The pipes are syntax: hidden, like the other markers. The
                    // columns keep their width because kerning does the work.
                    storage.addAttribute(.foregroundColor,
                                         value: UIColor.clear,
                                         range: NSRange(location: row.range.location + pipe, length: 1))
                }
                pipe += 1
            }

            for (column, cell) in TableCells.parse(line: text).enumerated() {
                guard cell.length > 0, column < table.widths.count else { continue }
                let width = ns.substring(with: cell).size(withAttributes: [.font: font]).width
                let padding = column == table.widths.count - 1 ? 0 : gap
                let kern = max(0, table.widths[column] - width + padding)
                storage.addAttribute(.kern,
                                     value: kern,
                                     range: NSRange(location: row.range.location + NSMaxRange(cell) - 1,
                                                    length: 1))
            }
        }
    }

    /// A `UITextView` draws `.link` spans with its tint colour and ignores the
    /// `.foregroundColor` attribute, so links need their own attributes.
    static func linkAttributes(palette: LeveePalette) -> [NSAttributedString.Key: Any] {
        [.foregroundColor: color(palette.link),
         .underlineStyle: NSUnderlineStyle.single.rawValue]
    }

    /// `[[Notiz|Alias]]` → `levee-note://note?target=Notiz`.
    static func wikilinkURL(in text: String, range: NSRange) -> URL? {
        var target = (text as NSString).substring(with: range)
        if target.hasPrefix("[[") { target.removeFirst(2) }
        if target.hasSuffix("]]") { target.removeLast(2) }
        if let pipe = target.firstIndex(of: "|") { target = String(target[..<pipe]) }
        if let hash = target.firstIndex(of: "#") { target = String(target[..<hash]) }
        target = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty,
              let encoded = target.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        return URL(string: "levee-note://note?target=\(encoded)")
    }

    private static func attributes(for kind: Token.Kind,
                                   palette: LeveePalette) -> [NSAttributedString.Key: Any] {
        switch kind {
        case .headingContent(let level):
            let sizes: [CGFloat] = [28, 22, 19, 17, 16, 16]
            let size = sizes[min(max(level, 1), 6) - 1]
            let weight: UIFont.Weight = level <= 2 ? .bold : .semibold
            return [.font: UIFont.systemFont(ofSize: size, weight: weight)]

        case .strongText:
            return [.font: UIFont.systemFont(ofSize: 16, weight: .bold)]

        case .emphasisText:
            return [.font: UIFont.italicSystemFont(ofSize: 16)]

        case .strikeText:
            return [.strikethroughStyle: NSUnderlineStyle.single.rawValue]

        case .highlightText:
            return [.backgroundColor: color(palette.accent).withAlphaComponent(0.28)]

        case .inlineCode:
            return [.font: UIFont.monospacedSystemFont(ofSize: 14, weight: .regular),
                    .backgroundColor: color(palette.field)]

        case .linkText, .wikilink:
            return [.foregroundColor: color(palette.link),
                    .underlineStyle: NSUnderlineStyle.single.rawValue]

        case .tag:
            return [.foregroundColor: color(palette.accentText)]

        case .codeContent:
            return [.font: UIFont.monospacedSystemFont(ofSize: 13, weight: .regular),
                    .backgroundColor: color(palette.field)]

        case .frontmatterContent:
            return [.font: UIFont.monospacedSystemFont(ofSize: 12.5, weight: .regular),
                    .foregroundColor: color(palette.secondaryText)]

        case .calloutKind:
            return [.foregroundColor: color(palette.accentText),
                    .font: UIFont.systemFont(ofSize: 15, weight: .semibold)]

        case .quoteContent:
            return [.foregroundColor: color(palette.secondaryText)]

        default:
            return [:]
        }
    }
}
