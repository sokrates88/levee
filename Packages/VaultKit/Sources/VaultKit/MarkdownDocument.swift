import Foundation

/// Byte-faithful view of a Markdown file: the text plus everything needed to
/// write it back exactly as it was read (BOM, encoding, line endings).
///
/// The app never re-serialises Markdown from a model. It keeps `text`, edits
/// `text`, and writes `text` back. This type only tracks the wrapping bytes.
public struct MarkdownDocument: Equatable {
    public var text: String
    public let encoding: String.Encoding
    public let hadByteOrderMark: Bool
    /// First line ending seen in the file: "\r\n", "\n" or "\r".
    public let lineEnding: String

    public init(text: String,
                encoding: String.Encoding = .utf8,
                hadByteOrderMark: Bool = false,
                lineEnding: String? = nil) {
        self.text = text
        self.encoding = encoding
        self.hadByteOrderMark = hadByteOrderMark
        self.lineEnding = lineEnding ?? MarkdownDocument.detectLineEnding(in: text)
    }

    public static func detectLineEnding(in text: String) -> String {
        let ns = text as NSString
        let limit = min(ns.length, 8192)
        for i in 0..<limit {
            let scalar = ns.character(at: i)
            if scalar == 0x0A { return "\n" }
            if scalar == 0x0D {
                let next = i + 1
                if next < ns.length, ns.character(at: next) == 0x0A { return "\r\n" }
                return "\r"
            }
        }
        return "\n"
    }

    // MARK: - Encoding

    public static func decode(_ data: Data) -> MarkdownDocument? {
        let bytes = [UInt8](data)

        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
            guard let text = String(data: data.dropFirst(3), encoding: .utf8) else { return nil }
            return MarkdownDocument(text: text, encoding: .utf8, hadByteOrderMark: true)
        }
        if bytes.starts(with: [0xFF, 0xFE]) {
            guard let text = String(data: data.dropFirst(2), encoding: .utf16LittleEndian) else { return nil }
            return MarkdownDocument(text: text, encoding: .utf16LittleEndian, hadByteOrderMark: true)
        }
        if bytes.starts(with: [0xFE, 0xFF]) {
            guard let text = String(data: data.dropFirst(2), encoding: .utf16BigEndian) else { return nil }
            return MarkdownDocument(text: text, encoding: .utf16BigEndian, hadByteOrderMark: true)
        }
        if let text = String(data: data, encoding: .utf8) {
            return MarkdownDocument(text: text, encoding: .utf8, hadByteOrderMark: false)
        }
        // Last resort: Latin-1 maps every byte, so nothing is ever lost.
        if let text = String(data: data, encoding: .isoLatin1) {
            return MarkdownDocument(text: text, encoding: .isoLatin1, hadByteOrderMark: false)
        }
        return nil
    }

    public func encoded() -> Data {
        var data = text.data(using: encoding) ?? Data(text.utf8)
        if hadByteOrderMark {
            switch encoding {
            case .utf16LittleEndian: data.insert(contentsOf: [0xFF, 0xFE], at: 0)
            case .utf16BigEndian: data.insert(contentsOf: [0xFE, 0xFF], at: 0)
            case .isoLatin1: break
            default: data.insert(contentsOf: [0xEF, 0xBB, 0xBF], at: 0)
            }
        }
        return data
    }

    /// True when decoding then encoding reproduces the input byte for byte.
    /// Used by the round-trip guard before the first save of a file.
    public static func isByteFaithful(_ data: Data) -> Bool {
        guard let document = decode(data) else { return false }
        return document.encoded() == data
    }

    /// A compact description of the first differing byte, for bug reports and
    /// for the "never touch the file" guard.
    public static func firstDifference(_ lhs: Data, _ rhs: Data) -> String? {
        if lhs == rhs { return nil }
        let a = [UInt8](lhs)
        let b = [UInt8](rhs)
        let limit = min(a.count, b.count)
        var index = 0
        while index < limit, a[index] == b[index] { index += 1 }
        return "byte \(index): \(lhs.count) vs \(rhs.count) bytes"
    }
}
