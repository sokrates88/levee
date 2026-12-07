import Foundation

/// Everything Levee knows about a vault at one moment.
///
/// Deliberately a value snapshot: the UI holds it, asks the store to change
/// one note, and gets a new snapshot back. No hidden mutations, no stale
/// in-memory copy that silently wins over the disk.
public struct NoteIndex {
    public struct Entry: Equatable, Identifiable {
        public let path: String
        public let title: String
        public let snippet: String
        public let modified: Date?
        public let size: Int
        public let tags: [String]
        public let links: [Wikilink]
        /// iCloud has not delivered the bytes yet, so title/snippet come from
        /// the file name and the body is unknown until the note is opened.
        public let isCloudPlaceholder: Bool

        public var id: String { path }

        public init(path: String,
                    title: String,
                    snippet: String,
                    modified: Date?,
                    size: Int = 0,
                    tags: [String],
                    links: [Wikilink],
                    isCloudPlaceholder: Bool = false) {
            self.path = path
            self.title = title
            self.snippet = snippet
            self.modified = modified
            self.size = size
            self.tags = tags
            self.links = links
            self.isCloudPlaceholder = isCloudPlaceholder
        }
    }

    public let entries: [Entry]

    public init(entries: [Entry]) {
        self.entries = entries
    }

    /// Builds the index by reading the notes that are on this device.
    ///
    /// Notes iCloud has evicted are **not** read: building a list must not pull
    /// a whole vault down the network. They appear with a file-name title and
    /// no snippet until the user opens them (`FileStore.download`).
    /// `previous` lets a refresh reuse entries whose file is unchanged, so
    /// opening the app does not re-read a whole vault from iCloud Drive.
    public static func build(store: FileStore, previous: NoteIndex? = nil) throws -> NoteIndex {
        let files = try VaultTree.noteEntries(root: store.vault.rootURL)
        var reused: [String: Entry] = [:]
        if let previous {
            for entry in previous.entries { reused[entry.path] = entry }
        }
        var entries: [Entry] = []
        for file in files {
            if let old = reused[file.path],
               !old.isCloudPlaceholder,
               old.modified == file.modified,
               old.size == file.size {
                entries.append(old)
                continue
            }
            if file.isCloudPlaceholder {
                entries.append(Entry(path: file.path,
                                     title: VaultTree.title(of: "", path: file.path),
                                     snippet: "",
                                     modified: file.modified,
                                     size: file.size,
                                     tags: [],
                                     links: [],
                                     isCloudPlaceholder: true))
                continue
            }
            guard let snapshot = try? store.read(path: file.path) else { continue }
            entries.append(Entry(path: file.path,
                                 title: VaultTree.title(of: snapshot.text, path: file.path),
                                 snippet: snippet(of: snapshot.text),
                                 modified: snapshot.modified,
                                 size: snapshot.size,
                                 tags: tags(in: snapshot.text),
                                 links: Wikilinks.parseAll(in: snapshot.text)))
        }
        return NoteIndex(entries: entries)
    }

    /// The first lines as readable prose. Block and inline markers are dropped
    /// the same way the editor hides them, so the list reads like the note:
    /// `## Currently reading - [[The Order of Time]]` becomes
    /// `Currently reading - The Order of Time`.
    public static func snippet(of text: String, limit: Int = 3) -> String {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != "---" && !$0.hasPrefix("title:") }
            .filter { !$0.hasPrefix("# ") }        // the H1 is the note title
            .map { plain($0) }
            .filter { !$0.isEmpty }
        return lines.prefix(limit).joined(separator: " ")
    }

    /// Strips Markdown syntax from one line of prose, keeping the words.
    public static func plain(_ line: String) -> String {
        var text = line
        while let first = text.first, first == "#" || first == ">" {
            text.removeFirst()
        }
        for prefix in ["- [ ] ", "- [x] ", "- [X] ", "- ", "* ", "+ "] where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
            break
        }
        if let ordered = text.range(of: "^[0-9]{1,3}\\. ", options: .regularExpression) {
            text.removeSubrange(ordered)
        }
        text = replacing("!?\\[\\[[^\\]|#]*(?:#[^\\]|]*)?\\|([^\\]]*)\\]\\]", in: text)   // [[x|alias]]
        text = replacing("!?\\[\\[([^\\]|#]*)(?:#[^\\]|]*)?\\]\\]", in: text)           // [[x]]
        text = replacing("\\[([^\\]]*)\\]\\([^)]*\\)", in: text)                        // [text](url)
        for marker in ["**", "__", "`", "*", "_"] {
            text = text.replacingOccurrences(of: marker, with: "")
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    private static func replacing(_ pattern: String, in text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: "$1")
    }

    /// Inline `#tags`, excluding headings and fenced code.
    public static func tags(in text: String) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        var inFence = false
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence.toggle()
                continue
            }
            if inFence || trimmed.hasPrefix("#") { continue }

            var index = trimmed.startIndex
            while index < trimmed.endIndex {
                if trimmed[index] == "#" {
                    let after = trimmed.index(after: index)
                    var end = after
                    while end < trimmed.endIndex, trimmed[end].isLetter || trimmed[end].isNumber
                        || trimmed[end] == "-" || trimmed[end] == "_" || trimmed[end] == "/" {
                        end = trimmed.index(after: end)
                    }
                    let tag = String(trimmed[after..<end])
                    if !tag.isEmpty, seen.insert(tag.lowercased()).inserted {
                        result.append(tag)
                    }
                    index = end
                } else {
                    index = trimmed.index(after: index)
                }
            }
        }
        return result
    }

    /// Notes that link to `path` (stem comparison, like Obsidian).
    public func backlinks(to path: String) -> [Entry] {
        let key = Wikilinks.noteKey(path)
        let stem = (key as NSString).lastPathComponent
        return entries.filter { entry in
            entry.links.contains { link in
                let target = Wikilinks.noteKey(link.target)
                return target == key || (target as NSString).lastPathComponent == stem
            }
        }
    }
}
