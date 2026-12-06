import Foundation

/// An Obsidian-style `[[target#heading|alias]]` link.
public struct Wikilink: Equatable {
    public let raw: String
    public let target: String
    public let heading: String?
    public let alias: String?

    public init(raw: String, target: String, heading: String? = nil, alias: String? = nil) {
        self.raw = raw
        self.target = target
        self.heading = heading
        self.alias = alias
    }

    /// What the reader sees when the link is rendered.
    public var displayText: String {
        alias ?? target
    }
}

public enum Wikilinks {

    private static let pattern = try! NSRegularExpression(pattern: "\\[\\[([^\\[\\]\\n]+?)\\]\\]")

    /// Every wikilink in `text`, in order of appearance. Empty targets
    /// (`[[]]`, `[[ ]]`) are dropped, exactly like the indexer does.
    public static func parseAll(in text: String) -> [Wikilink] {
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        var result: [Wikilink] = []

        pattern.enumerateMatches(in: text, options: [], range: range) { match, _, _ in
            guard let match, match.numberOfRanges >= 2 else { return }
            let inner = ns.substring(with: match.range(at: 1))
            let parts = parseInner(inner)
            guard let target = parts.target, !target.isEmpty else { return }
            result.append(Wikilink(raw: ns.substring(with: match.range),
                                   target: target,
                                   heading: parts.heading,
                                   alias: parts.alias))
        }
        return result
    }

    public struct Parts: Equatable {
        public var target: String?
        public var heading: String?
        public var alias: String?
    }

    /// `target#heading|alias` — `|` splits first, then `#`, because an alias
    /// may legitimately contain a `#`.
    public static func parseInner(_ inner: String) -> Parts {
        var parts = Parts()
        var rest = inner.trimmingCharacters(in: .whitespaces)

        if let pipe = rest.firstIndex(of: "|") {
            let alias = String(rest[rest.index(after: pipe)...]).trimmingCharacters(in: .whitespaces)
            rest = String(rest[..<pipe]).trimmingCharacters(in: .whitespaces)
            parts.alias = alias.isEmpty ? nil : alias
        }
        if let hash = rest.firstIndex(of: "#") {
            let heading = String(rest[rest.index(after: hash)...]).trimmingCharacters(in: .whitespaces)
            rest = String(rest[..<hash]).trimmingCharacters(in: .whitespaces)
            parts.heading = heading.isEmpty ? nil : heading
        }
        parts.target = rest.isEmpty ? nil : rest
        return parts
    }

    /// The note path a link points at, without extension handling: `Note` and
    /// `Note.md` both become `Note`. Sub-folder links (`a/Note`) are kept.
    public static func noteKey(_ target: String) -> String {
        let decoded = VaultPath.decode(target)
        if decoded.lowercased().hasSuffix(".md") {
            return String(decoded.dropLast(3))
        }
        return decoded
    }
}
