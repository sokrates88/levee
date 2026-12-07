import Foundation

/// Finds the `[[` the caret currently sits behind, so the editor can offer the
/// note titles that would complete it.
///
/// Everything here is plain string work, which is why it lives in the package
/// and not in the text view: the interesting cases (a link that is already
/// closed, a second `[[` on the same line, a caret at the very start) are
/// checked without a keyboard.
public enum WikilinkEditor {
    public struct Context: Equatable {
        /// What has been typed after `[[` so far.
        public let query: String
        /// From the opening `[[` up to the caret — what a pick replaces.
        public let replaceRange: NSRange

        public init(query: String, replaceRange: NSRange) {
            self.query = query
            self.replaceRange = replaceRange
        }
    }

    /// The open link before the caret, or nil when there is none.
    public static func context(in text: String, caret: Int) -> Context? {
        let ns = text as NSString
        guard caret >= 0, caret <= ns.length else { return nil }

        var openStart: Int?
        var index = caret
        while index > 0 {
            let character = ns.character(at: index - 1)
            if character == 0x0A { break }          // newline: links stay on one line
            if character == 0x5D { return nil }     // `]` — the link is already closed
            if character == 0x5B, index >= 2, ns.character(at: index - 2) == 0x5B {
                openStart = index - 2
                break
            }
            index -= 1
        }
        guard let start = openStart else { return nil }

        let query = ns.substring(with: NSRange(location: start + 2, length: caret - start - 2))
        guard !query.contains("[") else { return nil }
        return Context(query: query,
                       replaceRange: NSRange(location: start, length: caret - start))
    }

    /// Replaces the open link with a finished `[[title]]`.
    public static func completing(text: String,
                                  context: Context,
                                  title: String) -> (text: String, caret: Int) {
        let ns = text as NSString
        guard context.replaceRange.location + context.replaceRange.length <= ns.length else {
            return (text, context.replaceRange.location)
        }
        let link = "[[\(title)]]"
        let result = ns.replacingCharacters(in: context.replaceRange, with: link)
        return (result, context.replaceRange.location + (link as NSString).length)
    }

    /// Titles that could complete `query`: prefix matches first, then the ones
    /// that merely contain it. Ties keep the list's order.
    public static func matches(_ titles: [String], query: String, limit: Int = 6) -> [String] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        var seen = Set<String>()
        let candidates = titles.filter { seen.insert($0.lowercased()).inserted }

        guard !trimmed.isEmpty else { return Array(candidates.prefix(limit)) }

        let prefix = candidates.filter { $0.localizedCaseInsensitiveHasPrefix(trimmed) }
        let contains = candidates.filter {
            !$0.localizedCaseInsensitiveHasPrefix(trimmed)
                && $0.localizedCaseInsensitiveContains(trimmed)
        }
        return Array((prefix + contains).prefix(limit))
    }
}

private extension String {
    func localizedCaseInsensitiveHasPrefix(_ prefix: String) -> Bool {
        range(of: prefix, options: [.caseInsensitive, .anchored]) != nil
    }
}
