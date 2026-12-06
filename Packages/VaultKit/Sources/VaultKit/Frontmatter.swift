import Foundation

/// Line-level YAML frontmatter handling.
///
/// Deliberately *not* a YAML round-trip: parsing into a dictionary and dumping
/// it again reorders keys, drops comments and rewrites quoting. Instead we
/// splice only the line for the key that changed and leave every other line of
/// the block — and the whole body — untouched.
public enum Frontmatter {

    public struct Split: Equatable {
        public let bom: String
        /// Inner lines of the block, verbatim, without terminators.
        public let lines: [String]?
        /// Everything after the closing fence line (starts at the next line).
        public let body: String
        public let lineEnding: String
        /// Raw text of the opening fence ("---" or "--- " variants).
        public let openingFence: String?
        public let closingFence: String?
        /// Range of the block, from the first fence character to the end of
        /// the closing fence line.
        public let blockRange: NSRange?

        public var hadFrontmatter: Bool { lines != nil }
    }

    public static func split(_ text: String) -> Split {
        var bom = ""
        var body = text
        if body.hasPrefix("\u{FEFF}") {
            bom = "\u{FEFF}"
            body = String(body.dropFirst())
        }
        let lineEnding = MarkdownDocument.detectLineEnding(in: body)
        let ns = body as NSString
        let lines = Self.lines(ns)

        guard let first = lines.first,
              first.content.trimmingCharacters(in: .whitespaces) == "---" else {
            return Split(bom: bom, lines: nil, body: body, lineEnding: lineEnding,
                         openingFence: nil, closingFence: nil, blockRange: nil)
        }

        var inner: [String] = []
        for line in lines.dropFirst() {
            let trimmed = line.content.trimmingCharacters(in: .whitespaces)
            if trimmed == "---" || trimmed == "..." {
                let blockRange = NSRange(location: first.range.location,
                                         length: NSMaxRange(line.range) - first.range.location)
                let bodyStart = NSMaxRange(line.terminator) > 0 ? NSMaxRange(line.terminator) : NSMaxRange(line.range)
                let body = ns.substring(from: min(bodyStart, ns.length))
                return Split(bom: bom, lines: inner, body: body, lineEnding: lineEnding,
                             openingFence: first.content, closingFence: line.content,
                             blockRange: blockRange)
            }
            inner.append(line.content)
        }
        // No closing fence: not frontmatter, treat the whole file as body.
        return Split(bom: bom, lines: nil, body: body, lineEnding: lineEnding,
                     openingFence: nil, closingFence: nil, blockRange: nil)
    }

    /// The scalar value of `key` (no nested structures), or nil.
    public static func value(of key: String, in lines: [String]) -> String? {
        for line in lines {
            guard let (parsedKey, value) = keyValue(line), parsedKey == key else { continue }
            return value
        }
        return nil
    }

    /// Returns the block lines with `key` set to `value`, or removed when
    /// `value` is nil. Unrelated lines keep their exact spelling, order and
    /// comments. Returns the input unchanged when nothing would change.
    public static func set(_ key: String, value: String?, in lines: [String]) -> [String] {
        var result = lines
        if let index = result.firstIndex(where: { keyValue($0)?.0 == key }) {
            let current = keyValue(result[index])?.1
            if let value {
                if current == value { return lines }
                let indent = String(result[index].prefix { $0 == " " || $0 == "\t" })
                result[index] = "\(indent)\(key): \(format(value))"
            } else {
                result.remove(at: index)
            }
            return result
        }
        guard let value else { return lines }
        result.append("\(key): \(format(value))")
        return result
    }

    /// Splices a single key into the document. The body is never re-encoded.
    public static func setting(_ key: String, to value: String?, in text: String) -> String {
        let parts = split(text)

        guard let existing = parts.lines else {
            guard let value else { return text }
            let fence = parts.lineEnding
            let block = "---\(fence)\(key): \(format(value))\(fence)---\(fence)"
            return parts.bom + block + parts.body
        }

        let updated = set(key, value: value, in: existing)
        if updated == existing { return text }

        let eol = parts.lineEnding
        let opening = parts.openingFence ?? "---"
        let closing = parts.closingFence ?? "---"
        var rebuilt = parts.bom + opening + eol
        if !updated.isEmpty {
            rebuilt += updated.joined(separator: eol) + eol
        }
        rebuilt += closing
        if !parts.body.isEmpty { rebuilt += eol }
        rebuilt += parts.body
        return rebuilt
    }

    // MARK: - Helpers

    private struct Line {
        let content: String
        let range: NSRange
        let terminator: NSRange
    }

    private static func lines(_ ns: NSString) -> [Line] {
        var result: [Line] = []
        var index = 0
        while index < ns.length {
            var start = 0, end = 0, contentsEnd = 0
            ns.getLineStart(&start, end: &end, contentsEnd: &contentsEnd,
                            for: NSRange(location: index, length: 0))
            if end <= index { break }
            result.append(Line(content: ns.substring(with: NSRange(location: start, length: contentsEnd - start)),
                               range: NSRange(location: start, length: contentsEnd - start),
                               terminator: NSRange(location: contentsEnd, length: end - contentsEnd)))
            index = end
        }
        return result
    }

    /// Splits `key: value` at the first colon outside quotes. Comments and
    /// other lines return nil so they are never treated as a key.
    private static func keyValue(_ line: String) -> (String, String?)? {
        let trimmedStart = line.drop { $0 == " " || $0 == "\t" }
        guard !trimmedStart.isEmpty, !trimmedStart.hasPrefix("#"), !trimmedStart.hasPrefix("-") else { return nil }
        guard let colon = trimmedStart.firstIndex(of: ":") else { return nil }
        let key = String(trimmedStart[..<colon])
        guard !key.isEmpty, !key.contains(" ") else { return nil }
        var value = String(trimmedStart[trimmedStart.index(after: colon)...])
        value = value.trimmingCharacters(in: .whitespaces)
        if let hash = value.firstIndex(of: "#"), value.first != "\"", value.first != "'" {
            value = String(value[..<hash]).trimmingCharacters(in: .whitespaces)
        }
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        return (key, value.isEmpty ? nil : value)
    }

    private static func format(_ value: String) -> String {
        let needsQuotes = value.isEmpty
            || value.contains(": ")
            || value.hasPrefix("#")
            || value.hasPrefix("[")
            || value.hasPrefix("{")
            || value.hasPrefix("&")
            || value.hasPrefix("*")
            || value.hasPrefix("!")
            || value.hasPrefix("|")
            || value.hasPrefix(">")
            || value.hasPrefix("@")
            || value.hasPrefix("`")
            || value != value.trimmingCharacters(in: .whitespaces)
        return needsQuotes ? "\"\(value.replacingOccurrences(of: "\"", with: "\\\""))\"" : value
    }
}
