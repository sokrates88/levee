import Foundation

/// One line of the document with its block-level interpretation.
public struct BlockLine: Equatable {
    public enum Kind: Equatable {
        case frontmatterFence
        case frontmatterBody
        case blank
        case heading(level: Int)
        case fenceOpen(language: String?)
        case codeLine
        case fenceClose
        case tableHeader
        case tableDelimiter
        case tableRow
        case listItem(ordered: Bool, number: Int, indent: Int)
        case task(checked: Bool, indent: Int)
        case quote(depth: Int, callout: String?)
        case thematicBreak
        case paragraph
    }

    /// The line without its trailing newline characters.
    public let range: NSRange
    public let kind: Kind
    /// Syntax characters that may be hidden (`#`, `-`, `>`, `- [ ]`, fences).
    public let markerRange: NSRange?
    /// Where inline content starts on this line (after markers).
    public let contentRange: NSRange

    public init(range: NSRange, kind: Kind, markerRange: NSRange?, contentRange: NSRange) {
        self.range = range
        self.kind = kind
        self.markerRange = markerRange
        self.contentRange = contentRange
    }

    /// Bumped by one for lines that are never inline-scanned.
    public var isRawLiteral: Bool {
        switch kind {
        case .frontmatterFence, .frontmatterBody, .codeLine, .fenceOpen,
             .fenceClose, .tableDelimiter:
            return true
        default:
            return false
        }
    }
}

/// Line-oriented block classifier. Deliberately *not* a CommonMark parser:
/// we only need to know where blocks start so the renderer can style them and
/// so inline scanning knows which characters are syntax.
public enum BlockScanner {

    private static let heading = regex("^( {0,3})(#{1,6})([ \\t]|$)")
    private static let fence = regex("^( {0,3})(`{3,}|~{3,})([^`]*)$")
    private static let thematicBreak = regex("^ {0,3}([-*_])(?:[ \\t]*\\1){2,}[ \\t]*$")
    private static let orderedItem = regex("^( *)([0-9]{1,9})[.)][ \\t]+")
    private static let bulletItem = regex("^( *)([-*+])[ \\t]+")
    private static let taskBox = regex("^\\[([ xX])\\][ \\t]+")
    private static let quoteMarker = regex("^ {0,3}>[ \\t]?")
    private static let callout = regex("^\\[!([A-Za-z][A-Za-z0-9_-]*)\\][+-]?[ \\t]*")
    private static let tableDelimiter = regex(
        "^ {0,3}\\|?[ \\t]*:?-{1,}:?[ \\t]*(\\|[ \\t]*:?-{1,}:?[ \\t]*)*\\|?[ \\t]*$"
    )

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // A malformed pattern is a programming error, not a runtime condition.
        return try! NSRegularExpression(pattern: pattern)
    }

    public static func scan(_ text: String) -> [BlockLine] {
        let ns = text as NSString
        var result: [BlockLine] = []
        guard ns.length > 0 else { return result }

        let frontmatterClose = findFrontmatterClose(ns)
        var openFence: (fence: String, language: String?)?

        var index = 0
        while index < ns.length {
            var start = 0, end = 0, contentsEnd = 0
            ns.getLineStart(&start, end: &end, contentsEnd: &contentsEnd,
                            for: NSRange(location: index, length: 0))
            if end <= index { break } // defensive: no progress

            let lineRange = NSRange(location: start, length: max(0, contentsEnd - start))
            let raw = ns.substring(with: lineRange)
            let line = classify(raw: raw, range: lineRange,
                                lineNumber: result.count,
                                frontmatterClose: frontmatterClose,
                                openFence: &openFence)
            result.append(line)
            index = end
        }

        // A table's first row is its header, which the line-by-line pass
        // cannot know: it only becomes a header because a delimiter follows.
        for position in result.indices where result[position].kind == .tableDelimiter {
            let previous = position - 1
            guard previous >= 0, result[previous].kind == .tableRow else { continue }
            let row = result[previous]
            result[previous] = BlockLine(range: row.range,
                                         kind: .tableHeader,
                                         markerRange: row.markerRange,
                                         contentRange: row.contentRange)
        }
        return result
    }

    /// Index of the line that closes a leading `---` block, or nil.
    private static func findFrontmatterClose(_ ns: NSString) -> Int? {
        guard ns.length > 0 else { return nil }
        var start = 0, end = 0, contentsEnd = 0
        ns.getLineStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: 0, length: 0))
        let first = ns.substring(with: NSRange(location: start, length: max(0, contentsEnd - start)))
        guard first.trimmingCharacters(in: .whitespaces) == "---" else { return nil }

        var index = end
        var lineNumber = 1
        while index < ns.length {
            var s = 0, e = 0, ce = 0
            ns.getLineStart(&s, end: &e, contentsEnd: &ce, for: NSRange(location: index, length: 0))
            if e <= index { return nil }
            let content = ns.substring(with: NSRange(location: s, length: max(0, ce - s)))
            let trimmed = content.trimmingCharacters(in: .whitespaces)
            if trimmed == "---" || trimmed == "..." { return lineNumber }
            lineNumber += 1
            index = e
        }
        return nil
    }

    private static func classify(raw: String, range: NSRange,
                                 lineNumber: Int,
                                 frontmatterClose: Int?,
                                 openFence: inout (fence: String, language: String?)?) -> BlockLine {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        let whole = NSRange(location: 0, length: (raw as NSString).length)

        // Frontmatter block.
        if let close = frontmatterClose, lineNumber <= close {
            let marker: NSRange? = (lineNumber == 0 || lineNumber == close)
                ? NSRange(location: range.location, length: whole.length)
                : nil
            return BlockLine(range: range,
                             kind: lineNumber == 0 || lineNumber == close ? .frontmatterFence : .frontmatterBody,
                             markerRange: marker,
                             contentRange: NSRange(location: NSMaxRange(range), length: 0))
        }

        // Inside an open code fence: nothing is interpreted.
        if let fence = openFence {
            let closing = trimmed.hasPrefix(fence.fence) && trimmed.count >= fence.fence.count
                && trimmed.allSatisfy { $0 == "`" || $0 == "~" || $0 == " " }
            if closing {
                openFence = nil
                return BlockLine(range: range,
                                 kind: .fenceClose,
                                 markerRange: whole,
                                 contentRange: NSRange(location: NSMaxRange(range), length: 0))
            }
            return BlockLine(range: range, kind: .codeLine, markerRange: nil, contentRange: range)
        }

        if trimmed.isEmpty {
            return BlockLine(range: range, kind: .blank, markerRange: nil, contentRange: range)
        }

        // Fence open.
        if let m = firstMatch(fence, in: raw), m.numberOfRanges >= 3 {
            let markerRange = merge(m.range(at: 1), m.range(at: 2))
            var language: String?
            let info = (raw as NSString).substring(with: m.range(at: 3)).trimmingCharacters(in: .whitespaces)
            if !info.isEmpty { language = info.split(separator: " ").first.map(String.init) }
            openFence = (fence: (raw as NSString).substring(with: m.range(at: 2)), language: language)
            return BlockLine(range: range,
                             kind: .fenceOpen(language: language),
                             markerRange: offset(markerRange, by: range.location),
                             contentRange: NSRange(location: NSMaxRange(range), length: 0))
        }

        if firstMatch(heading, in: raw) != nil,
           let m = firstMatch(heading, in: raw), m.numberOfRanges >= 3 {
            let hashes = m.range(at: 2)
            let level = hashes.length
            let markerEnd = NSMaxRange(hashes)
            let contentStart = markerEnd + min(1, max(0, whole.length - markerEnd))
            return BlockLine(range: range,
                             kind: .heading(level: level),
                             markerRange: offset(hashes, by: range.location),
                             contentRange: NSRange(location: range.location + contentStart,
                                                   length: max(0, whole.length - contentStart)))
        }

        if firstMatch(thematicBreak, in: raw) != nil {
            return BlockLine(range: range, kind: .thematicBreak,
                             markerRange: offset(whole, by: range.location),
                             contentRange: NSRange(location: NSMaxRange(range), length: 0))
        }

        // Table: delimiter row only counts when it looks like a table row.
        if trimmed.contains("|"), firstMatch(tableDelimiter, in: raw) != nil,
           trimmed.allSatisfy({ "|-: \t".contains($0) }) {
            return BlockLine(range: range, kind: .tableDelimiter, markerRange: nil, contentRange: range)
        }

        // Quote (possibly callout).
        if let q = firstMatch(quoteMarker, in: raw) {
            var depth = 1
            var contentStart = NSMaxRange(q.range(at: 0))
            while contentStart < whole.length {
                let rest = (raw as NSString).substring(from: contentStart)
                if let nested = firstMatch(quoteMarker, in: rest) {
                    depth += 1
                    contentStart += NSMaxRange(nested.range(at: 0))
                } else {
                    break
                }
            }
            var calloutKind: String?
            let rest = (raw as NSString).substring(from: contentStart)
            if let c = firstMatch(callout, in: rest) {
                calloutKind = (rest as NSString).substring(with: c.range(at: 1)).lowercased()
                contentStart += NSMaxRange(c.range(at: 0))
            }
            return BlockLine(range: range,
                             kind: .quote(depth: depth, callout: calloutKind),
                             markerRange: offset(NSRange(location: 0, length: contentStart), by: range.location),
                             contentRange: NSRange(location: range.location + min(contentStart, whole.length),
                                                   length: max(0, whole.length - contentStart)))
        }

        // List item, possibly a task.
        if let bullet = firstMatch(bulletItem, in: raw), bullet.numberOfRanges >= 3 {
            let indent = bullet.range(at: 1).length
            let marker = merge(bullet.range(at: 1), bullet.range(at: 2))
            return listLine(raw: raw, range: range, indent: indent,
                            markerEnd: NSMaxRange(bullet.range(at: 0)),
                            markerRange: marker, ordered: false, number: 0)
        }
        if let ordered = firstMatch(orderedItem, in: raw), ordered.numberOfRanges >= 3 {
            let indent = ordered.range(at: 1).length
            let number = Int((raw as NSString).substring(with: ordered.range(at: 2))) ?? 1
            let marker = merge(ordered.range(at: 1), ordered.range(at: 2))
            return listLine(raw: raw, range: range, indent: indent,
                            markerEnd: NSMaxRange(ordered.range(at: 0)),
                            markerRange: marker, ordered: true, number: number)
        }

        if trimmed.contains("|") {
            return BlockLine(range: range, kind: .tableRow, markerRange: nil, contentRange: range)
        }

        return BlockLine(range: range, kind: .paragraph, markerRange: nil, contentRange: range)
    }

    private static func listLine(raw: String, range: NSRange, indent: Int, markerEnd: Int,
                                 markerRange: NSRange, ordered: Bool, number: Int) -> BlockLine {
        let whole = (raw as NSString).length
        let rest = (raw as NSString).substring(from: min(markerEnd, whole))
        if let box = firstMatch(taskBox, in: rest) {
            let checked = (rest as NSString).substring(with: box.range(at: 1)).lowercased() == "x"
            let contentStart = markerEnd + NSMaxRange(box.range(at: 0))
            return BlockLine(range: range,
                             kind: .task(checked: checked, indent: indent),
                             markerRange: offset(NSRange(location: 0, length: contentStart), by: range.location),
                             contentRange: NSRange(location: range.location + min(contentStart, whole),
                                                   length: max(0, whole - contentStart)))
        }
        return BlockLine(range: range,
                         kind: .listItem(ordered: ordered, number: number, indent: indent),
                         markerRange: offset(markerRange, by: range.location),
                         contentRange: NSRange(location: range.location + min(markerEnd, whole),
                                               length: max(0, whole - markerEnd)))
    }

    // MARK: - Small helpers

    private static func offset(_ r: NSRange, by delta: Int) -> NSRange {
        NSRange(location: r.location + delta, length: r.length)
    }

    /// Union of two ranges that tolerates `NSNotFound` components.
    private static func merge(_ a: NSRange, _ b: NSRange) -> NSRange {
        if a.location == NSNotFound { return b }
        if b.location == NSNotFound { return a }
        let start = Swift.min(a.location, b.location)
        let end = Swift.max(NSMaxRange(a), NSMaxRange(b))
        return NSRange(location: start, length: end - start)
    }

    private static func firstMatch(_ regex: NSRegularExpression, in string: String) -> NSTextCheckingResult? {
        regex.firstMatch(in: string, options: [], range: NSRange(location: 0, length: (string as NSString).length))
    }

}
