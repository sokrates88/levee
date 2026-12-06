import Foundation
import MarkdownCore

// A tiny harness instead of XCTest: `swift test` needs a full Xcode install,
// and the point of this probe is to be runnable on a bare machine.

var failures = 0
var checks = 0

func check(_ condition: Bool, _ message: String) {
    checks += 1
    if !condition {
        failures += 1
        print("FAIL  \(message)")
    }
}

func checkEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String) {
    checks += 1
    if actual != expected {
        failures += 1
        print("FAIL  \(message)\n      expected: \(expected)\n      actual:   \(actual)")
    }
}

let w = { (s: String) -> Int in (s as NSString).length }

// MARK: - Headings

do {
    let text = "# Title\n"
    let doc = DocumentScanner.scan(text)
    checkEqual(doc.lines.count, 1, "one line")
    checkEqual(doc.lines[0].kind, .heading(level: 1), "h1 block")
    let marker = doc.tokens.first { $0.isMarker }
    checkEqual(marker?.range, NSRange(location: 0, length: 1), "h1 marker range")
    let content = doc.tokens.first { if case .headingContent = $0.kind { return true }; return false }
    checkEqual(content?.range, NSRange(location: 2, length: 5), "h1 content range")
}

// MARK: - Inline spans never overlap

// Multi-line on purpose: a scanner that forgets to shift line-relative
// offsets into document coordinates only shows up past the first line.
do {
    let text = """
    # Title with **bold** and `code`

    Some *italic*, ~~strike~~, ==mark== and a [link](https://x.dev).

    - [x] done item
    > [!note] Callout
    ![alt](img/a.png)
    ![[attachments/b.png|300]]
    [[Note#Heading|Alias]] and #tag
    """
    let doc = DocumentScanner.scan(text)
    // A marker and the span it belongs to may describe the same characters
    // (an image and its `![[…]]` syntax are the same range by design).
    // Two *styled* spans over one character would be a real bug.
    var owner = [Int](repeating: -1, count: w(text))
    var overlap = false
    for (index, token) in doc.tokens.enumerated() where token.range.length > 0 {
        if NSMaxRange(token.range) > owner.count {
            overlap = true
            continue
        }
        for i in token.range.location..<NSMaxRange(token.range) {
            let previous = owner[i]
            if previous >= 0, previous != index {
                let other = doc.tokens[previous]
                let allowed = token.isMarker || other.isMarker
                    || token.isContainer || other.isContainer
                if !allowed {
                    overlap = true
                    print("      overlap: \(other.kind) \(other.range) vs \(token.kind) \(token.range)")
                }
            }
            owner[i] = index
        }
    }
    check(!overlap, "inline tokens may not overlap")
    check(doc.tokens.contains { if case .strongText = $0.kind { return true }; return false }, "bold detected")
    check(doc.tokens.contains { if case .inlineCode = $0.kind { return true }; return false }, "code detected")
    check(doc.tokens.contains { if case .tag = $0.kind { return true }; return false }, "tag detected")
}

// MARK: - Unclosed markers stay literal

do {
    let doc = DocumentScanner.scan("a **b\n")
    check(!doc.tokens.contains { if case .strongText = $0.kind { return true }; return false },
          "unclosed bold must not produce a span")
}

// MARK: - Hide Active Line Markers (default ON)

do {
    let text = "Intro\n# Title\nBody\n"
    let doc = DocumentScanner.scan(text)
    checkEqual(MarkerVisibility.hiddenRanges(in: doc, caret: 8, hideActiveLineMarkers: true),
               [NSRange(location: 6, length: 1)],
               "default ON hides the marker on the caret line")
    check(MarkerVisibility.hiddenRanges(in: doc, caret: 8, hideActiveLineMarkers: false).isEmpty,
          "turned off reveals the marker on the caret line")
    checkEqual(MarkerVisibility.hiddenRanges(in: doc, caret: 0, hideActiveLineMarkers: false),
               [NSRange(location: 6, length: 1)],
               "turned off still hides markers on other lines")
}

// MARK: - Blocks

do {
    let doc = DocumentScanner.scan("```swift\nlet a = 1\n```\n# After\n")
    checkEqual(doc.lines.count, 4, "fence block lines")
    checkEqual(doc.lines[1].kind, .codeLine, "fence body")
    checkEqual(doc.lines[2].kind, .fenceClose, "fence close")
    checkEqual(doc.lines[3].kind, .heading(level: 1), "heading after fence")
}

do {
    let doc = DocumentScanner.scan("| a | b |\n| --- | --- |\n| 1 | 2 |\n")
    checkEqual(doc.lines.map(\.kind), [.tableHeader, .tableDelimiter, .tableRow], "table lines")
}

// MARK: - Table cells (the cell editor edits exactly one range)

do {
    let text = "| Feature | Levee |\n| --- | ---: |\n| `a|b` | **yes** |\n"
    let doc = DocumentScanner.scan(text)
    let cells = doc.tokens.compactMap { token -> (Int, Int, NSRange)? in
        if case let .tableCell(row, column) = token.kind { return (row, column, token.range) }
        return nil
    }
    let ns = text as NSString
    // Only content rows carry cells; the |---| delimiter row does not.
    checkEqual(cells.count, 4, "two content rows, two cells each")
    if cells.count == 4 {
        checkEqual(ns.substring(with: cells[0].2), "Feature", "header cell trimmed")
        checkEqual(ns.substring(with: cells[1].2), "Levee", "second header cell")
        checkEqual(cells[2].0, 1, "second physical row is row 1")
        checkEqual(ns.substring(with: cells[2].2), "`a|b`", "escaped pipe inside code stays in its cell")
        checkEqual(ns.substring(with: cells[3].2), "**yes**", "inline markup is part of the cell range")
    }
    check(doc.tokens.contains { if case .strongText = $0.kind { return true }; return false },
          "inline styling still applies inside a cell")
}

do {
    let ranges = TableCells.parse(line: "a | b")
    checkEqual(ranges.count, 2, "row without outer pipes")
    checkEqual(TableCells.parse(line: "| only |").count, 1, "single cell row")
    checkEqual(TableCells.parse(line: "").count, 0, "empty line has no cells")
}

do {
    let doc = DocumentScanner.scan("> [!warning] Careful\n")
    var callout: String?
    if case let .quote(_, value) = doc.lines[0].kind { callout = value }
    checkEqual(callout, "warning", "callout kind")
}

do {
    let doc = DocumentScanner.scan("![[attachments/b.png|300]]\n")
    var width: Int?
    var source: String?
    for token in doc.tokens {
        if case let .image(_, src, w) = token.kind { source = src; width = w }
    }
    checkEqual(source, "attachments/b.png", "embed source")
    checkEqual(width, 300, "embed width")
}

do {
    let text = "---\ntitle: x\n---\n# Body\n"
    let doc = DocumentScanner.scan(text)
    checkEqual(doc.lines[0].kind, .frontmatterFence, "frontmatter open")
    checkEqual(doc.lines[1].kind, .frontmatterBody, "frontmatter body")
    checkEqual(doc.lines[3].kind, .heading(level: 1), "body after frontmatter")
}

// MARK: - Scale

do {
    let row = "- [ ] a task item with **bold** and `code` and #tag\n"
    let big = String(repeating: "# Heading\n\n" + row + "\n", count: 1200)
    let start = Date()
    let doc = DocumentScanner.scan(big)
    let elapsed = Date().timeIntervalSince(start)
    check(doc.tokens.count > 1000, "large document produced tokens")
    check(elapsed < 2.0, String(format: "scan of %d chars took %.2fs", w(big), elapsed))
    print(String(format: "info  scanned %d chars in %.3fs (%d tokens)",
                 w(big), elapsed, doc.tokens.count))
}

print("")
print(failures == 0
      ? "OK  \(checks) checks passed"
      : "FAILED  \(failures) of \(checks) checks failed")
exit(failures == 0 ? 0 : 1)
