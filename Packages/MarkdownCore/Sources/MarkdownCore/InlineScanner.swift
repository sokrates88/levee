import Foundation

/// Inline (within one line) scanner: emphasis, code spans, links, images,
/// wikilinks and tags. Every match is masked so spans never overlap — the
/// renderer applies attributes in one pass and two attributes can never fight
/// over the same character.
public enum InlineScanner {

    public struct Result {
        public let tokens: [Token]
        public let masked: [Bool]
    }

    // MARK: Patterns

    private static let codeSpan = compile("(`+)([\\s\\S]+?)\\1")
    private static let wikilink = compile("(!?)\\[\\[([^\\[\\]\\n]+?)\\]\\]")
    private static let inlineImage = compile("!\\[([^\\]\\n]*)\\]\\(\\s*<?([^)\\s>]+)>?(?:\\s+\"[^\"]*\")?\\s*\\)")
    private static let inlineLink = compile("\\[([^\\]\\n]+)\\]\\(\\s*<?([^)\\s>]*)>?(?:\\s+\"[^\"]*\")?\\s*\\)")
    private static let strongSpan = compile("(\\*\\*|__)(?=\\S)([\\s\\S]+?)(?<=\\S)\\1")
    private static let strikeSpan = compile("~~(?=\\S)([\\s\\S]+?)(?<=\\S)~~")
    private static let highlightSpan = compile("==(?=\\S)([\\s\\S]+?)(?<=\\S)==")
    private static let emphasisSpan = compile("(?<![\\w\\\\*_])(\\*|_)(?=\\S)([\\s\\S]+?)(?<=\\S)\\1(?![\\w*_])")
    private static let hashtag = compile("(?<![\\w\\\\&#])#([\\p{L}\\p{N}_/-]+)")

    private static func compile(_ pattern: String) -> NSRegularExpression {
        return try! NSRegularExpression(pattern: pattern)
    }

    /// Scans one line. Both `contentRange` and the returned ranges are
    /// **line-relative**; the caller shifts them into document coordinates.
    /// `contentRange` is where inline content starts (after block markers);
    /// `block` lets the scanner skip literal lines entirely.
    public static func scan(line: String, contentRange: NSRange, block: BlockLine.Kind) -> Result {
        let local = line as NSString
        guard local.length > 0 else { return Result(tokens: [], masked: []) }

        switch block {
        case .frontmatterFence, .frontmatterBody, .codeLine, .fenceOpen,
             .fenceClose, .tableDelimiter, .blank, .thematicBreak:
            return Result(tokens: [], masked: [])
        default:
            break
        }

        // Scan inside `contentRange` but keep absolute offsets.
        let start = max(0, contentRange.location)
        let length = max(0, min(contentRange.length, local.length - start))
        let window = NSRange(location: 0, length: length)
        let slice = local.substring(with: NSRange(location: start, length: length)) as NSString

        var masked = [Bool](repeating: false, count: slice.length)
        var tokens: [Token] = []

        func free(_ range: NSRange) -> Bool {
            guard range.location != NSNotFound, range.length > 0 else { return false }
            guard NSMaxRange(range) <= masked.count else { return false }
            for i in range.location..<NSMaxRange(range) where masked[i] { return false }
            return true
        }

        func mask(_ range: NSRange) {
            for i in range.location..<NSMaxRange(range) where i < masked.count { masked[i] = true }
        }

        func emit(_ kind: Token.Kind, _ range: NSRange) {
            tokens.append(Token(kind: kind, range: NSRange(location: start + range.location,
                                                           length: range.length)))
        }

        func each(_ regex: NSRegularExpression, _ body: (NSTextCheckingResult) -> Void) {
            regex.enumerateMatches(in: slice as String, options: [], range: window) { match, _, _ in
                if let match { body(match) }
            }
        }

        // 1. Code spans win over everything else.
        each(codeSpan) { m in
            guard m.numberOfRanges >= 3, free(m.range) else { return }
            let ticks = m.range(at: 1)
            let inner = m.range(at: 2)
            emit(.codeMarker, NSRange(location: ticks.location, length: ticks.length))
            emit(.inlineCode, inner)
            emit(.codeMarker, NSRange(location: NSMaxRange(inner),
                                      length: ticks.length))
            mask(m.range)
        }

        // 2. Wikilinks and embeds: [[target#heading|alias]], ![[image.png|300]].
        each(wikilink) { m in
            guard m.numberOfRanges >= 3, free(m.range) else { return }
            let isEmbed = m.range(at: 1).length > 0
            let inner = slice.substring(with: m.range(at: 2))
            let parsed = WikilinkParts.parse(inner)
            guard let target = parsed.target, !target.isEmpty else { return }

            if isEmbed {
                emit(.imageSyntax, m.range)
                emit(.image(alt: parsed.alias ?? target,
                            source: target,
                            width: parsed.width),
                     m.range)
            } else {
                // Only the brackets are syntax. Marking the whole match would
                // hide the link text with them.
                let inner = m.range(at: 2)
                let open = NSRange(location: m.range.location,
                                   length: inner.location - m.range.location)
                if open.length > 0 { emit(.wikilinkSyntax, open) }
                let close = NSRange(location: NSMaxRange(inner),
                                    length: NSMaxRange(m.range) - NSMaxRange(inner))
                if close.length > 0 { emit(.wikilinkSyntax, close) }
                emit(.wikilink(target: target,
                               heading: parsed.heading,
                               alias: parsed.alias),
                     m.range)
            }
            mask(m.range)
        }

        // 3. Standard images and links.
        each(inlineImage) { m in
            guard m.numberOfRanges >= 3, free(m.range) else { return }
            let alt = slice.substring(with: m.range(at: 1))
            let source = slice.substring(with: m.range(at: 2))
            emit(.imageSyntax, m.range)
            emit(.image(alt: alt, source: source, width: nil), m.range)
            mask(m.range)
        }
        each(inlineLink) { m in
            guard m.numberOfRanges >= 3, free(m.range) else { return }
            let label = m.range(at: 1)
            let destination = slice.substring(with: m.range(at: 2))
            emit(.linkSyntax, NSRange(location: m.range.location,
                                      length: label.location - m.range.location))
            emit(.linkText(destination: destination), label)
            let tail = NSRange(location: NSMaxRange(label),
                               length: NSMaxRange(m.range) - NSMaxRange(label))
            if tail.length > 0 { emit(.linkSyntax, tail) }
            mask(m.range)
        }

        // 4. Emphasis family, strongest first so `**bold**` never reads as
        //    two italics.
        each(strongSpan) { m in
            guard m.numberOfRanges >= 3, free(m.range) else { return }
            let delimiter = m.range(at: 1)
            let inner = m.range(at: 2)
            emit(.strongMarker, NSRange(location: delimiter.location, length: delimiter.length))
            emit(.strongText, inner)
            emit(.strongMarker, NSRange(location: NSMaxRange(inner), length: delimiter.length))
            mask(m.range)
        }
        each(strikeSpan) { m in
            guard m.numberOfRanges >= 2, free(m.range) else { return }
            let inner = m.range(at: 1)
            emit(.strikeMarker, NSRange(location: m.range.location, length: 2))
            emit(.strikeText, inner)
            emit(.strikeMarker, NSRange(location: NSMaxRange(inner), length: 2))
            mask(m.range)
        }
        each(highlightSpan) { m in
            guard m.numberOfRanges >= 2, free(m.range) else { return }
            let inner = m.range(at: 1)
            emit(.highlightMarker, NSRange(location: m.range.location, length: 2))
            emit(.highlightText, inner)
            emit(.highlightMarker, NSRange(location: NSMaxRange(inner), length: 2))
            mask(m.range)
        }
        each(emphasisSpan) { m in
            guard m.numberOfRanges >= 3, free(m.range) else { return }
            let delimiter = m.range(at: 1)
            let inner = m.range(at: 2)
            emit(.emphasisMarker, NSRange(location: delimiter.location, length: delimiter.length))
            emit(.emphasisText, inner)
            emit(.emphasisMarker, NSRange(location: NSMaxRange(inner), length: delimiter.length))
            mask(m.range)
        }

        // 5. Tags last — they may appear inside emphasis.
        each(hashtag) { m in
            guard m.numberOfRanges >= 2, free(m.range) else { return }
            emit(.tag(name: slice.substring(with: m.range(at: 1))), m.range)
            mask(m.range)
        }

        return Result(tokens: tokens, masked: masked)
    }
}

/// `[[target#heading|alias]]` and `![[image.png|300]]` inner parsing.
public enum WikilinkParts {
    public struct Parts: Equatable {
        public var target: String?
        public var heading: String?
        public var alias: String?
        public var width: Int?
    }

    public static func parse(_ inner: String) -> Parts {
        var result = Parts()
        var rest = inner.trimmingCharacters(in: .whitespaces)

        if let pipe = rest.firstIndex(of: "|") {
            let suffix = String(rest[rest.index(after: pipe)...]).trimmingCharacters(in: .whitespaces)
            rest = String(rest[..<pipe]).trimmingCharacters(in: .whitespaces)
            if let pixels = Int(suffix), pixels > 0 {
                result.width = pixels
            } else {
                result.alias = suffix.isEmpty ? nil : suffix
            }
        }
        if let hash = rest.firstIndex(of: "#") {
            let heading = String(rest[rest.index(after: hash)...]).trimmingCharacters(in: .whitespaces)
            rest = String(rest[..<hash]).trimmingCharacters(in: .whitespaces)
            result.heading = heading.isEmpty ? nil : heading
        }
        result.target = rest.isEmpty ? nil : rest
        return result
    }
}
