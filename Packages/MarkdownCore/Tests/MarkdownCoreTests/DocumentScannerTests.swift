import XCTest
@testable import MarkdownCore

final class DocumentScannerTests: XCTestCase {

    private func scan(_ text: String) -> ScannedDocument {
        DocumentScanner.scan(text)
    }

    func testHeadingMarkerAndContent() {
        let doc = scan("# Title\n")
        XCTAssertEqual(doc.lines.count, 1)
        XCTAssertEqual(doc.lines.first?.kind, .heading(level: 1))

        let marker = doc.tokens.first { $0.isMarker }
        XCTAssertEqual(marker?.range, NSRange(location: 0, length: 1))

        let content = doc.tokens.first {
            if case .headingContent = $0.kind { return true } else { return false }
        }
        XCTAssertEqual(content?.range, NSRange(location: 2, length: 5))
    }

    func testBoldInsideParagraph() {
        let doc = scan("a **b** c\n")
        let strong = doc.tokens.filter {
            if case .strongText = $0.kind { return true } else { return false }
        }
        XCTAssertEqual(strong.count, 1)
        XCTAssertEqual(strong.first?.range, NSRange(location: 4, length: 1))

        let markers = doc.tokens.filter { $0.isMarker }
        XCTAssertEqual(markers.map(\.range), [
            NSRange(location: 2, length: 2),
            NSRange(location: 5, length: 2)
        ])
    }

    func testUnclosedEmphasisProducesNoToken() {
        let doc = scan("a **b\n")
        XCTAssertFalse(doc.tokens.contains {
            if case .strongText = $0.kind { return true } else { return false }
        })
    }

    func testCodeSpanWinsOverEmphasis() {
        let doc = scan("`**not bold**`\n")
        XCTAssertTrue(doc.tokens.contains {
            if case .inlineCode = $0.kind { return true } else { return false }
        })
        XCTAssertFalse(doc.tokens.contains {
            if case .strongText = $0.kind { return true } else { return false }
        })
    }

    func testTokensNeverOverlap() {
        let sample = """
        # Title with **bold** and `code`

        Some *italic*, ~~strike~~, ==mark== and a [link](https://x.dev).

        - [x] done item
        > [!note] Callout
        ![alt](img/a.png)
        ![[attachments/b.png|300]]
        [[Note#Heading|Alias]] and #tag
        """
        let doc = scan(sample)
        // A marker and the span it belongs to may cover the same characters
        // (an image and its `![[…]]` syntax are the same range by design).
        // Two conflicting *content* spans over one character would be a bug.
        var owners = [Int](repeating: -1, count: (sample as NSString).length)
        for (index, token) in doc.tokens.enumerated() where token.range.length > 0 {
            XCTAssertLessThanOrEqual(NSMaxRange(token.range), owners.count,
                                     "token out of bounds: \(token)")
            guard NSMaxRange(token.range) <= owners.count else { continue }
            for i in token.range.location..<NSMaxRange(token.range) {
                let previous = owners[i]
                if previous >= 0, previous != index {
                    let other = doc.tokens[previous]
                    let allowed = token.isMarker || other.isMarker
                        || token.isContainer || other.isContainer
                    XCTAssertTrue(allowed,
                                  "overlap between \(token.kind) and \(other.kind) at \(i)")
                }
                owners[i] = index
            }
        }
    }

    func testImageEmbedWithWidth() {
        let doc = scan("![[attachments/b.png|300]]\n")
        let image = doc.tokens.compactMap { token -> (String, Int?)? in
            if case let .image(_, source, width) = token.kind { return (source, width) }
            return nil
        }.first
        XCTAssertEqual(image?.0, "attachments/b.png")
        XCTAssertEqual(image?.1, 300)
    }

    func testCalloutKind() {
        let doc = scan("> [!warning] Careful\n")
        let kinds = doc.lines.compactMap { line -> String? in
            if case let .quote(_, callout) = line.kind { return callout }
            return nil
        }
        XCTAssertEqual(kinds, ["warning"])
    }

    func testCodeFenceClosesBlock() {
        let doc = scan("```swift\nlet a = 1\n```\n# After\n")
        XCTAssertEqual(doc.lines.count, 4)
        XCTAssertEqual(doc.lines[1].kind, .codeLine)
        XCTAssertEqual(doc.lines[2].kind, .fenceClose)
        XCTAssertEqual(doc.lines[3].kind, .heading(level: 1))
    }

    func testTableLines() {
        let doc = scan("| a | b |\n| --- | --- |\n| 1 | 2 |\n")
        // The first row is a header only because a delimiter follows it.
        XCTAssertEqual(doc.lines.map(\.kind), [.tableHeader, .tableDelimiter, .tableRow])
    }

    func testTableCellRanges() {
        let text = "| a | b |\n| --- | --- |\n| 1 | 2 |\n"
        let doc = scan(text)
        let cells = doc.tokens.compactMap { token -> String? in
            guard case .tableCell = token.kind else { return nil }
            return (text as NSString).substring(with: token.range)
        }
        XCTAssertEqual(cells, ["a", "b", "1", "2"])
    }

    func testFrontmatterLinesAreLiteral() {
        let doc = scan("---\ntitle: x\ntags: [a]\n---\n# Body\n")
        XCTAssertEqual(doc.lines[0].kind, .frontmatterFence)
        XCTAssertEqual(doc.lines[1].kind, .frontmatterBody)
        XCTAssertEqual(doc.lines[3].kind, .frontmatterFence)
        XCTAssertEqual(doc.lines[4].kind, .heading(level: 1))
        XCTAssertFalse(doc.tokens.contains { $0.isMarker && $0.range.length == 0 })
    }

    // MARK: - Hide Active Line Markers

    func testHideActiveLineMarkersTrueHidesEveryMarker() {
        let text = "Intro\n# Title\nBody\n"
        let doc = scan(text)
        let hidden = MarkerVisibility.hiddenRanges(in: doc, caret: 8, hideActiveLineMarkers: true)
        XCTAssertEqual(hidden, [NSRange(location: 6, length: 1)])
    }

    func testHideActiveLineMarkersFalseRevealsCaretLine() {
        let text = "Intro\n# Title\nBody\n"
        let doc = scan(text)
        let hidden = MarkerVisibility.hiddenRanges(in: doc, caret: 8, hideActiveLineMarkers: false)
        XCTAssertTrue(hidden.isEmpty, "the heading marker must stay visible on the caret line")
    }

    func testHideActiveLineMarkersFalseHidesOtherLines() {
        let text = "Intro\n# Title\nBody\n"
        let doc = scan(text)
        let hidden = MarkerVisibility.hiddenRanges(in: doc, caret: 1, hideActiveLineMarkers: false)
        XCTAssertEqual(hidden, [NSRange(location: 6, length: 1)])
    }

    func testNoCaretHidesEverything() {
        let text = "# A\n## B\n"
        let doc = scan(text)
        let hidden = MarkerVisibility.hiddenRanges(in: doc, caret: nil, hideActiveLineMarkers: false)
        XCTAssertEqual(hidden.count, 2)
    }
}
