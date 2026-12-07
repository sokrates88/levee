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

        // Tables: monospace keeps the pipes roughly aligned, the header row a
        // touch heavier. A `|---|---|` line is pure syntax, so it is collapsed
        // like any other marker instead of being read as content.
        for line in document.lines {
            guard line.kind == .tableHeader || line.kind == .tableRow || line.kind == .tableDelimiter else { continue }
            let lineRange = NSRange(location: line.range.location, length: line.range.length)
            guard lineRange.length > 0, NSMaxRange(lineRange) <= storage.length else { continue }
            let weight: UIFont.Weight = line.kind == .tableHeader ? .semibold : .regular
            storage.addAttribute(.font,
                                 value: UIFont.monospacedSystemFont(ofSize: 13.5, weight: weight),
                                 range: lineRange)
        }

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

        if hideActiveLineMarkers {
            for line in document.lines where line.kind == .tableDelimiter {
                let content = line.contentRange.length > 0 ? line.contentRange : line.range
                guard content.length > 0, NSMaxRange(content) <= storage.length else { continue }
                storage.addAttribute(.foregroundColor, value: UIColor.clear, range: content)
                storage.addAttribute(.font, value: UIFont.systemFont(ofSize: 0.1), range: content)
                storage.addAttribute(.kern, value: -CGFloat(content.length) * 0.1, range: content)
            }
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
