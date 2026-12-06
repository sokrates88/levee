import Foundation

/// The complete scan of one document: block lines plus every inline token.
public struct ScannedDocument {
    public let text: String
    public let lines: [BlockLine]
    public let tokens: [Token]

    public init(text: String, lines: [BlockLine], tokens: [Token]) {
        self.text = text
        self.lines = lines
        self.tokens = tokens
    }

    /// Index of the line containing `location`, or nil when out of bounds.
    public func lineIndex(containing location: Int) -> Int? {
        guard !lines.isEmpty else { return nil }
        var low = 0
        var high = lines.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let line = lines[mid]
            if location < line.range.location {
                high = mid - 1
            } else if location > NSMaxRange(line.range) + 1 {
                low = mid + 1
            } else {
                return mid
            }
        }
        return min(max(low, 0), lines.count - 1)
    }
}

public enum DocumentScanner {

    public static func scan(_ text: String) -> ScannedDocument {
        let lines = BlockScanner.scan(text)
        var tokens: [Token] = []
        // Row index inside the current table, reset when a non-table line comes.
        var tableRow = 0

        for line in lines {
            if line.kind != .tableHeader, line.kind != .tableRow, line.kind != .tableDelimiter {
                tableRow = 0
            }
            let raw = (text as NSString).substring(with: line.range)

            if let marker = line.markerRange, marker.length > 0 {
                switch line.kind {
                case .heading(let level):
                    tokens.append(Token(kind: .headingMarker(level: level), range: marker))
                case .fenceOpen, .fenceClose:
                    tokens.append(Token(kind: .fenceMarker, range: marker))
                case .frontmatterFence:
                    tokens.append(Token(kind: .frontmatterFence, range: marker))
                case .quote:
                    tokens.append(Token(kind: .quoteMarker, range: marker))
                case .listItem:
                    tokens.append(Token(kind: .listMarker, range: marker))
                case .task:
                    tokens.append(Token(kind: .taskMarker, range: marker))
                default:
                    break
                }
            }

            switch line.kind {
            case .heading(let level):
                if line.contentRange.length > 0 {
                    tokens.append(Token(kind: .headingContent(level: level), range: line.contentRange))
                }
            case .quote(_, let callout):
                if let callout {
                    tokens.append(Token(kind: .calloutKind(callout), range: line.contentRange))
                }
            case .task(let checked, _):
                // The checkbox replaces the whole `- [ ] ` prefix, so it takes
                // the marker range rather than the line.
                tokens.append(Token(kind: .checkbox(checked: checked),
                                    range: line.markerRange ?? line.range))
            case .fenceOpen(let language):
                tokens.append(Token(kind: .codeContent(language: language), range: line.range))
            case .codeLine:
                tokens.append(Token(kind: .codeContent(language: nil), range: line.range))
            case .frontmatterBody:
                tokens.append(Token(kind: .frontmatterContent, range: line.range))
            case .tableHeader, .tableRow:
                for (column, cell) in TableCells.parse(line: raw).enumerated() where cell.length > 0 {
                    tokens.append(Token(kind: .tableCell(row: tableRow, column: column),
                                        range: NSRange(location: line.range.location + cell.location,
                                                       length: cell.length)))
                }
                tableRow += 1
            default:
                break
            }

            // `InlineScanner` works in line-relative coordinates (it must: the
            // regexes run on the line slice). Everything above is document
            // absolute, so shift the results once, here.
            let inline = InlineScanner.scan(line: raw,
                                            contentRange: relativeContentRange(of: line),
                                            block: line.kind)
            for token in inline.tokens {
                tokens.append(Token(kind: token.kind,
                                    range: NSRange(location: token.range.location + line.range.location,
                                                   length: token.range.length)))
            }
        }

        return ScannedDocument(text: text, lines: lines, tokens: tokens)
    }

    private static func relativeContentRange(of line: BlockLine) -> NSRange {
        let start = max(0, line.contentRange.location - line.range.location)
        let length = max(0, min(line.contentRange.length, line.range.length - start))
        return NSRange(location: start, length: length)
    }
}

/// Which syntax characters are hidden right now.
///
/// This is the whole "Hide Active Line Markers" feature as a pure function:
///  - `hideActiveLineMarkers == true`  → *every* marker is hidden, including
///    the line the caret is on (pure WYSIWYG).
///  - `hideActiveLineMarkers == false` → markers are hidden only on lines the
///    caret does not touch (Typora / Obsidian live preview).
public enum MarkerVisibility {

    public static func hiddenRanges(in document: ScannedDocument,
                                    caret: Int?,
                                    hideActiveLineMarkers: Bool) -> [NSRange] {
        let activeLine: Int? = {
            guard !hideActiveLineMarkers, let caret else { return nil }
            return document.lineIndex(containing: caret)
        }()

        var hidden: [NSRange] = []
        for token in document.tokens where token.isMarker && token.range.length > 0 {
            if let activeLine {
                let line = document.lineIndex(containing: token.range.location)
                if line == activeLine { continue }
            }
            hidden.append(token.range)
        }
        return hidden
    }
}
