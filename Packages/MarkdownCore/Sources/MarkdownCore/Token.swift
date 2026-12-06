import Foundation

/// A scanned span of the Markdown source.
///
/// A token never owns text: it is a *range* plus an interpretation. The editor
/// renders tokens, it never rewrites them back into the buffer. That is what
/// keeps saving lossless.
public struct Token: Equatable {
    public enum Kind: Equatable {
        // MARK: Markers (syntax characters that may be hidden)

        case headingMarker(level: Int)
        case listMarker
        case quoteMarker
        case taskMarker
        case fenceMarker
        case frontmatterFence
        case codeMarker
        case strongMarker
        case emphasisMarker
        case strikeMarker
        case highlightMarker
        case linkSyntax
        case imageSyntax
        case wikilinkSyntax

        // MARK: Styled spans (rendered, never hidden)

        case headingContent(level: Int)
        case strongText
        case emphasisText
        case strikeText
        case highlightText
        case inlineCode
        case linkText(destination: String)
        case image(alt: String, source: String, width: Int?)
        case wikilink(target: String, heading: String?, alias: String?)
        case tag(name: String)
        case checkbox(checked: Bool)
        case codeContent(language: String?)
        case tableCell(row: Int, column: Int)
        case frontmatterContent
        case calloutKind(String)
        case listContent
        case quoteContent
    }

    public let kind: Kind
    /// Range in UTF-16 units, exactly like `NSRange` over `NSString` and like
    /// TextKit / `UITextView` selections. Never a `String.Index`.
    public let range: NSRange

    public init(kind: Kind, range: NSRange) {
        self.kind = kind
        self.range = range
    }

    /// True for tokens that consist only of syntax characters, i.e. the ones
    /// the renderer may collapse when markers are hidden.
    public var isMarker: Bool {
        switch kind {
        case .headingMarker, .listMarker, .quoteMarker, .taskMarker,
             .fenceMarker, .frontmatterFence, .codeMarker, .strongMarker,
             .emphasisMarker, .strikeMarker, .highlightMarker,
             .linkSyntax, .imageSyntax, .wikilinkSyntax:
            return true
        default:
            return false
        }
    }

    /// True for spans that carry styling (used to build attributes).
    public var isStyledSpan: Bool {
        switch kind {
        case .headingContent, .strongText, .emphasisText, .strikeText,
             .highlightText, .inlineCode, .linkText, .codeContent,
             .frontmatterContent, .listContent, .quoteContent:
            return true
        default:
            return false
        }
    }

    /// Block-level containers. A heading's text span legitimately contains the
    /// inline spans inside it, so containers may overlap anything; two
    /// *inline* spans over one character would be a bug.
    public var isContainer: Bool {
        switch kind {
        case .headingContent, .listContent, .quoteContent, .calloutKind,
             .codeContent, .frontmatterContent, .checkbox, .tableCell:
            return true
        default:
            return false
        }
    }
}
