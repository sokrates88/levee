import Foundation

/// One entry in the vault folder tree.
public struct VaultEntry: Equatable, Identifiable {
    public let path: String
    public let name: String
    public let isFolder: Bool
    public let modified: Date?
    public let size: Int
    /// iCloud Drive has not downloaded the bytes yet; reading the note has to
    /// trigger the download first.
    public let isCloudPlaceholder: Bool

    public var id: String { path }

    public init(path: String,
                name: String,
                isFolder: Bool,
                modified: Date?,
                size: Int,
                isCloudPlaceholder: Bool = false) {
        self.path = path
        self.name = name
        self.isFolder = isFolder
        self.modified = modified
        self.size = size
        self.isCloudPlaceholder = isCloudPlaceholder
    }

    public var isMarkdown: Bool { !isFolder && VaultPath.isMarkdown(name) }
    public var isAttachmentFolder: Bool { isFolder && name.hasPrefix("_") || isFolder && name == Attachments.defaultFolder }
}

/// Directory listing with the rules an Obsidian vault expects.
public enum VaultTree {

    /// Folders that are implementation detail, never content.
    public static let hiddenFolders: Set<String> = [".obsidian", ".git", ".trash", ".solomd", ".obsidian-git"]

    /// Lists one level. Folders first, then names in Finder order.
    public static func list(folder: URL, includeHidden: Bool = false) throws -> [VaultEntry] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey,
                                     .fileSizeKey, .nameKey, .isUbiquitousItemKey]
        // Hidden files are listed deliberately: an iCloud note that is not
        // downloaded is stored as `.<name>.icloud`, and skipping hidden files
        // would make those notes disappear from the vault.
        let contents = try FileManager.default.contentsOfDirectory(at: folder,
                                                                  includingPropertiesForKeys: keys,
                                                                  options: [])
        var entries: [VaultEntry] = []
        var seenNames = Set<String>()

        for url in contents {
            let diskName = url.lastPathComponent
            let placeholderRealName = CloudFiles.realName(forPlaceholder: diskName)
            let isPlaceholder = placeholderRealName != nil
            let name = placeholderRealName ?? diskName

            if !isPlaceholder, !includeHidden, name.hasPrefix(".") { continue }
            if hiddenFolders.contains(name) { continue }
            // A downloaded file wins over its placeholder twin.
            if seenNames.contains(name) { continue }
            seenNames.insert(name)

            let values = try? url.resourceValues(forKeys: Set(keys))
            let isFolder = values?.isDirectory ?? false
            entries.append(VaultEntry(path: name,
                                      name: name,
                                      isFolder: isFolder,
                                      modified: values?.contentModificationDate,
                                      size: values?.fileSize ?? 0,
                                      isCloudPlaceholder: isPlaceholder))
        }
        return entries.sorted { lhs, rhs in
            if lhs.isFolder != rhs.isFolder { return lhs.isFolder }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    /// Every Markdown file in the vault, as vault-relative paths.
    public static func notePaths(root: URL, includeHidden: Bool = false) throws -> [String] {
        try noteEntries(root: root, includeHidden: includeHidden).map(\.path)
    }

    /// Every note with its entry metadata, including whether iCloud still has
    /// to deliver the bytes. Callers use the flag to avoid downloading a whole
    /// vault just to build a list.
    public static func noteEntries(root: URL, includeHidden: Bool = false) throws -> [VaultEntry] {
        var results: [VaultEntry] = []
        try walk(url: root, prefix: "", includeHidden: includeHidden, into: &results)
        return results.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private static func walk(url: URL, prefix: String,
                             includeHidden: Bool,
                             into results: inout [VaultEntry]) throws {
        for entry in try list(folder: url, includeHidden: includeHidden) {
            let path = prefix.isEmpty ? entry.name : prefix + "/" + entry.name
            if entry.isFolder {
                // Attachments and hidden folders are content-invisible.
                if entry.name == Attachments.defaultFolder { continue }
                if entry.name.hasSuffix(".assets") { continue }
                try walk(url: url.appendingPathComponent(entry.name),
                         prefix: path,
                         includeHidden: includeHidden,
                         into: &results)
            } else if VaultPath.isMarkdown(entry.name) {
                results.append(VaultEntry(path: path,
                                          name: entry.name,
                                          isFolder: false,
                                          modified: entry.modified,
                                          size: entry.size,
                                          isCloudPlaceholder: entry.isCloudPlaceholder))
            }
        }
    }

    /// The title a note shows: the first line of the body with its Markdown
    /// stripped — a heading, a sentence, a list item, whatever the first line
    /// is. Only a note with nothing but blank lines falls back to its file
    /// name. The frontmatter block is skipped, so `title: x` never wins.
    public static func title(of text: String, path: String) -> String {
        let body = Frontmatter.split(text).body
        for line in body.components(separatedBy: .newlines) {
            let title = plain(line)
            if title.isEmpty { continue }
            return String(title.prefix(120))
        }
        let name = (path as NSString).lastPathComponent
        return name.lowercased().hasSuffix(".md") ? String(name.dropLast(3)) : name
    }

    /// One line of Markdown as the words a reader would see.
    static func plain(_ line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return "" }
        // Fences and rules are syntax, not a title.
        if text.hasPrefix("```") || text == "---" || text == "***" { return "" }

        // Block markers: headings, quotes, bullets, numbers, checkboxes.
        while let first = text.first, first == "#" || first == ">" { text.removeFirst() }
        if text.hasPrefix("- [ ] ") || text.hasPrefix("- [x] ") {
            text.removeFirst(6)
        } else if text.hasPrefix("- ") || text.hasPrefix("* ") || text.hasPrefix("+ ") {
            text.removeFirst(2)
        } else if let dot = text.firstIndex(of: "."),
                  !text[text.startIndex..<dot].isEmpty,
                  text[text.startIndex..<dot].allSatisfy({ $0.isNumber }),
                  text[text.index(after: dot)] == " " {
            text = String(text[text.index(dot, offsetBy: 2)...])
        }

        // Inline markers.
        for token in ["**", "__", "~~", "==", "`", "[[", "]]", "*", "_"] {
            text = text.replacingOccurrences(of: token, with: "")
        }
        text = text.replacingOccurrences(of: "  ", with: " ")
        return text.trimmingCharacters(in: .whitespaces)
    }
}
