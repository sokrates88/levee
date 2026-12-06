import Foundation

/// Splits a GFM table row into its cells.
///
/// Ranges are line-relative and trimmed of padding spaces, so a cell editor can
/// select exactly the text of one cell without touching the pipes or the
/// alignment spaces. Escaped pipes (`\|`) and pipes inside code spans stay part
/// of the cell.
public enum TableCells {

    /// One trimmed content range per cell, in order.
    public static func parse(line: String) -> [NSRange] {
        let ns = line as NSString
        guard ns.length > 0 else { return [] }

        var separators: [Int] = []
        var index = 0
        var inCode = false

        while index < ns.length {
            let character = ns.character(at: index)
            if character == 0x5C { // backslash escapes the next character
                index += 2
                continue
            }
            if character == 0x60 { // ` toggles a code span
                inCode.toggle()
            } else if character == 0x7C, !inCode { // |
                separators.append(index)
            }
            index += 1
        }

        guard !separators.isEmpty else { return [] }

        // Every separator closes a span; the text after the last one is the
        // final span.
        var spans: [NSRange] = []
        var start = 0
        for separator in separators {
            spans.append(NSRange(location: start, length: separator - start))
            start = separator + 1
        }
        spans.append(NSRange(location: start, length: ns.length - start))

        // A leading or trailing pipe produces an empty outer span, not a cell.
        if let first = spans.first, trimmed(first, in: ns).length == 0 {
            spans.removeFirst()
        }
        if let last = spans.last, trimmed(last, in: ns).length == 0 {
            spans.removeLast()
        }
        return spans.map { trimmed($0, in: ns) }
    }

    private static func trimmed(_ range: NSRange, in ns: NSString) -> NSRange {
        var start = max(0, range.location)
        var end = min(NSMaxRange(range), ns.length)
        while start < end, isSpace(ns.character(at: start)) { start += 1 }
        while end > start, isSpace(ns.character(at: end - 1)) { end -= 1 }
        return NSRange(location: start, length: end - start)
    }

    private static func isSpace(_ character: unichar) -> Bool {
        character == 0x20 || character == 0x09
    }
}
