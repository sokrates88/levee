import Foundation
import VaultKit

var failures = 0
var checks = 0

func check(_ condition: Bool, _ message: String) {
    checks += 1
    if !condition {
        failures += 1
        print("FAIL  \(message)")
    }
}

/// `Data.contains(Data)` needs macOS 13; the probe also runs on 12.
func dataContains(_ data: Data, _ needle: [UInt8]) -> Bool {
    let hay = [UInt8](data)
    guard !needle.isEmpty, hay.count >= needle.count else { return false }
    var i = 0
    while i <= hay.count - needle.count {
        if hay[i] == needle[0] {
            var j = 1
            while j < needle.count, hay[i + j] == needle[j] { j += 1 }
            if j == needle.count { return true }
        }
        i += 1
    }
    return false
}

func checkEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String) {
    checks += 1
    if actual != expected {
        failures += 1
        print("FAIL  \(message)\n      expected: \(expected)\n      actual:   \(actual)")
    }
}

// MARK: - Round trip over every fixture (requirement 4)

do {
    let candidates = [
        "Tests/VaultKitTests/Fixtures",
        "Packages/VaultKit/Tests/VaultKitTests/Fixtures"
    ]
    var directory: URL?
    for candidate in candidates {
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(candidate)
        if FileManager.default.fileExists(atPath: url.path) { directory = url; break }
    }

    if let directory {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension == "md" } ?? []
        check(files.count >= 4, "expected at least 4 fixtures, found \(files.count)")
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard let data = try? Data(contentsOf: file) else {
                check(false, "cannot read \(file.lastPathComponent)")
                continue
            }
            guard let document = MarkdownDocument.decode(data) else {
                check(false, "cannot decode \(file.lastPathComponent)")
                continue
            }
            checkEqual(document.encoded(), data, "byte-identical round trip: \(file.lastPathComponent)")
        }
        print("info  round trip passed for \(files.count) fixtures")
    } else {
        check(false, "fixtures directory not found (run from the package or repo root)")
    }
}

// MARK: - Encoding corner cases

do {
    let bom = Data([0xEF, 0xBB, 0xBF]) + Data("# Titel\n".utf8)
    checkEqual(MarkdownDocument.decode(bom)?.encoded(), bom, "UTF-8 BOM preserved")
    let crlf = Data("# A\r\n\r\nText\r\n".utf8)
    checkEqual(MarkdownDocument.decode(crlf)?.lineEnding, "\r\n", "CRLF detected")
    checkEqual(MarkdownDocument.decode(crlf)?.encoded(), crlf, "CRLF preserved")
    let latin1 = Data([0x23, 0x20, 0xE9, 0x0A]) // "# é\n" in Latin-1
    checkEqual(MarkdownDocument.decode(latin1)?.encoded(), latin1, "non-UTF8 bytes survive")
}

// MARK: - Frontmatter is spliced, never re-serialised

do {
    let sample = """
    ---
    title: Aurora
    # a human wrote this comment
    tags: [work, aurora]
    ---
    # Body

    Keep it small.
    """
    let same = Frontmatter.setting("title", to: "Aurora", in: sample)
    checkEqual(same, sample, "unchanged value leaves the file byte-identical")

    let updated = Frontmatter.setting("title", to: "Aurora 2", in: sample)
    check(updated.contains("# a human wrote this comment"), "comment survives an edit")
    check(updated.contains("title: Aurora 2"), "value changed")
    check(updated.hasSuffix("# Body\n\nKeep it small."), "body untouched")

    let added = Frontmatter.setting("status", to: "active", in: sample)
    checkEqual(Frontmatter.split(added).lines?.last, "status: active", "new key appended in block")

    let removed = Frontmatter.setting("tags", to: nil, in: sample)
    check(!removed.contains("tags:"), "key removed")
    check(removed.contains("title: Aurora"), "other keys kept")

    let crlfDoc = "---\r\ntitle: A\r\n---\r\nBody\r\n"
    let crlfUpdated = Frontmatter.setting("title", to: "B", in: crlfDoc)
    check(!crlfUpdated.replacingOccurrences(of: "\r\n", with: "").contains("\n"),
          "no stray LF introduced into a CRLF file")

    let plain = "# Hello\n\ntext\n"
    checkEqual(Frontmatter.setting("title", to: nil, in: plain), plain, "no frontmatter, nothing to remove")
    check(Frontmatter.setting("title", to: "Hi", in: plain).hasPrefix("---\ntitle: Hi\n---\n"),
          "frontmatter created when needed")

    checkEqual(Frontmatter.split("---\ntitle: x\n").hadFrontmatter, false, "unclosed fence is not frontmatter")
}

// MARK: - Wikilinks

do {
    let links = Wikilinks.parseAll(in: "See [[Note]], [[Note#Heading]] and [[Note#H|Alias]].")
    checkEqual(links.count, 3, "three wikilinks")
    checkEqual(links[0].target, "Note", "plain target")
    checkEqual(links[1].heading, "Heading", "heading")
    checkEqual(links[2].alias, "Alias", "alias")
    check(Wikilinks.parseAll(in: "[[]] [[  ]]").isEmpty, "empty targets dropped")
    checkEqual(Wikilinks.parseInner("Note|C# Grundlagen").alias, "C# Grundlagen", "alias may contain #")
}

// MARK: - Paths

do {
    checkEqual(VaultPath.normalize("a/./b/../c"), "a/c", "normalize")
    checkEqual(VaultPath.resolve("attachments/a.png", relativeTo: "notes/n.md"),
               "notes/attachments/a.png", "resolve relative")
    checkEqual(VaultPath.resolve("a%20b.png", relativeTo: "n.md"), "a b.png", "percent decoding")
    checkEqual(VaultPath.link(from: "notes/n.md", to: "notes/attachments/a.png"),
               "attachments/a.png", "shortest relative link")
    checkEqual(VaultPath.link(from: "notes/n.md", to: "img/a.png"), "../img/a.png", "parent link")
}

// MARK: - Attachments

do {
    var components = DateComponents()
    components.year = 2026; components.month = 12; components.day = 6
    components.hour = 10; components.minute = 15; components.second = 0
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
    let date = calendar.date(from: components)!

    let name = Attachments.fileName(originalName: "Mein Foto (1).PNG",
                                    fileExtension: "png",
                                    date: date,
                                    timeZone: TimeZone(identifier: "Europe/Berlin")!)
    checkEqual(name, "20261206-101500-mein-foto-1.png", "attachment name")

    let collided = Attachments.fileName(originalName: "foto.jpeg",
                                        fileExtension: "jpeg",
                                        date: date,
                                        timeZone: TimeZone(identifier: "Europe/Berlin")!,
                                        existing: ["20261206-101500-foto.jpg"])
    checkEqual(collided, "20261206-101500-foto-2.jpg", "collision suffix and jpeg→jpg")

    checkEqual(Attachments.obsidianEmbed(path: "attachments/a.png"), "![[attachments/a.png]]", "embed")
    checkEqual(Attachments.obsidianEmbed(path: "attachments/a.png", width: 300),
               "![[attachments/a.png|300]]", "embed with width")
    checkEqual(Attachments.vaultPath(fileName: "a.png"), "attachments/a.png", "default folder")
}

// MARK: - Vault: tree, store, conflicts, attachments

do {
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("levee-probe-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let vault = VaultHandle(url: root)
    let store = FileStore(vault: vault)

    // create + read
    try store.createNote(path: "notes/Welcome.md", text: "# Welcome\n\nHello **world**.\n")
    check(store.exists(path: "notes/Welcome.md"), "note created")
    let first = try store.read(path: "notes/Welcome.md")
    checkEqual(first.text, "# Welcome\n\nHello **world**.\n", "note read back verbatim")

    // unchanged save must not touch the file
    let outcome = try store.save(text: first.text, to: "notes/Welcome.md", expectedModified: first.modified)
    checkEqual(outcome, .unchanged, "identical text is not written")

    // edit through the frontmatter splice, then save
    let withProperty = Frontmatter.setting("status", to: "active", in: first.text)
    let second = try store.save(text: withProperty, to: "notes/Welcome.md", expectedModified: first.modified)
    switch second {
    case .written:
        check(true, "edit written")
    default:
        check(false, "edit should have been written, got \(second)")
    }
    let reread = try store.read(path: "notes/Welcome.md")
    check(reread.text.contains("status: active"), "frontmatter key present on disk")
    check(reread.text.hasSuffix("Hello **world**.\n"), "body untouched by the splice")

    // conflict: the file changed underneath us
    try "# Changed elsewhere\n".write(to: root.appendingPathComponent("notes/Welcome.md"),
                                     atomically: true, encoding: .utf8)
    var conflicted = false
    do {
        _ = try store.save(text: "stale", to: "notes/Welcome.md", expectedModified: reread.modified)
    } catch FileStoreError.conflict {
        conflicted = true
    } catch {
        check(false, "unexpected error \(error)")
    }
    check(conflicted, "concurrent write is reported as a conflict")

    // CRLF survives a store round trip
    try store.createNote(path: "crlf.md", text: "# A\r\n\r\nText\r\n")
    let crlfSnapshot = try store.read(path: "crlf.md")
    checkEqual(crlfSnapshot.document.lineEnding, "\r\n", "CRLF detected through the store")
    let edited = try store.save(text: crlfSnapshot.text + "More\r\n",
                                to: "crlf.md",
                                expectedModified: crlfSnapshot.modified)
    if case .written = edited { check(true, "CRLF edit written") } else { check(false, "CRLF edit not written") }
    let bytes = try Data(contentsOf: root.appendingPathComponent("crlf.md"))
    check(dataContains(bytes, [0x0D, 0x0A]), "CRLF kept after edit")
    // The real invariant: every LF is part of a CRLF, and no bare CR is left.
    do {
        let raw = [UInt8](bytes)
        var bareLF = 0
        var bareCR = 0
        for (index, byte) in raw.enumerated() {
            if byte == 0x0A, index == 0 || raw[index - 1] != 0x0D { bareLF += 1 }
            if byte == 0x0D, index + 1 >= raw.count || raw[index + 1] != 0x0A { bareCR += 1 }
        }
        check(bareLF == 0, "no bare LF introduced (\(bareLF))")
        check(bareCR == 0, "no bare CR left behind (\(bareCR))")
    }

    // path safety
    var escaped = false
    do { _ = try store.read(path: "../outside.md") } catch { escaped = true }
    check(escaped, "paths outside the vault are rejected")

    // attachments
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let a = try store.storeAttachment(data: Data([0x89, 0x50]), originalName: "Foto.PNG",
                                      fileExtension: "png", date: date,
                                      timeZone: TimeZone(identifier: "Europe/Berlin")!)
    let b = try store.storeAttachment(data: Data([0x89, 0x50]), originalName: "Foto.PNG",
                                      fileExtension: "png", date: date,
                                      timeZone: TimeZone(identifier: "Europe/Berlin")!)
    check(a.hasPrefix("attachments/"), "attachment goes to attachments/, got \(a)")
    check(a != b, "second attachment with the same name gets a counter")
    check(FileManager.default.fileExists(atPath: root.appendingPathComponent(a).path),
          "attachment bytes exist on disk")

    // tree
    try store.createNote(path: ".obsidian/workspace.md", text: "# hidden\n")
    try store.createNote(path: "attachments/notes-should-not-count.md", text: "x\n")
    let paths = try VaultTree.notePaths(root: root)
    check(paths.contains("notes/Welcome.md"), "tree finds the note")
    check(!paths.contains { $0.hasPrefix(".obsidian") }, "tree skips .obsidian")
    check(!paths.contains { $0.hasPrefix("attachments") }, "tree skips attachments")

    // index
    try store.createNote(path: "notes/Linker.md", text: "# Linker\n\nSee [[Welcome]]. #books\n")
    let index = try NoteIndex.build(store: store)
    checkEqual(index.entries.count, paths.count + 1, "index covers every note")
    checkEqual(index.backlinks(to: "notes/Welcome.md").map(\.path), ["notes/Linker.md"], "backlink found")
    checkEqual(NoteIndex.tags(in: "# one\n\ntext #books and #work/misc\n```\n#notatag\n```\n"),
               ["books", "work/misc"], "tags ignore headings and fenced code")
    // iCloud: an evicted note is a hidden placeholder on disk and must still
    // appear in the tree, without a duplicate when the file is downloaded.
    try Data("# Cloud note\n".utf8).write(to: root.appendingPathComponent(".Cloud.md.icloud"))
    let cloudPaths = try VaultTree.notePaths(root: root)
    check(cloudPaths.contains("Cloud.md"), "evicted iCloud note is listed")
    checkEqual(cloudPaths.filter { $0 == "Cloud.md" }.count, 1, "no duplicate for a placeholder")

    // The index must list the evicted note without reading it (no mass download).
    let cloudIndex = try NoteIndex.build(store: store)
    let cloudEntry = cloudIndex.entries.first { $0.path == "Cloud.md" }
    check(cloudEntry != nil, "evicted note appears in the index")
    checkEqual(cloudEntry?.isCloudPlaceholder, true, "entry is marked as a placeholder")
    checkEqual(cloudEntry?.snippet, "", "placeholder has no snippet (body not downloaded)")
    checkEqual(cloudEntry?.title, "Cloud", "placeholder title falls back to the file name")
    // Renaming keeps the folder, refuses to overwrite, and deleting is idempotent.
    try store.createNote(path: "notes/Old.md", text: "# Old\n")
    try store.rename(path: "notes/Old.md", to: "notes/New.md")
    check(!store.exists(path: "notes/Old.md"), "rename removes the old path")
    checkEqual(try store.read(path: "notes/New.md").text, "# Old\n", "rename keeps the bytes")
    do {
        try store.rename(path: "notes/New.md", to: "notes/Welcome.md")
        check(false, "rename onto an existing note must fail")
    } catch {
        check(true, "rename refuses to overwrite")
    }
    try store.delete(path: "notes/New.md")
    check(!store.exists(path: "notes/New.md"), "delete removes the note")
    try store.delete(path: "notes/New.md")
    check(true, "delete is idempotent")

    checkEqual(CloudFiles.realName(forPlaceholder: ".Note.md.icloud"), "Note.md", "placeholder name mapping")
    checkEqual(CloudFiles.realName(forPlaceholder: "Note.md"), nil, "normal names are not placeholders")
    checkEqual(CloudFiles.realName(forPlaceholder: ".hidden"), nil, "plain dotfiles are not placeholders")
    check(!CloudFiles.isPlaceholder("attachments/a.png.icloud"), "suffix alone is not a placeholder")

    checkEqual(VaultTree.title(of: "---\ntitle: x\n---\n# Real Title\n", path: "a.md"),
               "Real Title", "title from heading")
    checkEqual(VaultTree.title(of: "just text", path: "folder/My Note.md"),
               "just text", "the first line is the title")
    checkEqual(VaultTree.title(of: "\n \n", path: "folder/My Note.md"),
               "My Note", "an empty note falls back to the file name")
    checkEqual(VaultTree.title(of: "- [ ] buy milk\nmore", path: "x.md"),
               "buy milk", "a task line loses its box")
    checkEqual(VaultTree.title(of: "## **Bold** title", path: "x.md"),
               "Bold title", "markers and emphasis are stripped")
}

// MARK: - Trash

do {
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("levee-trash-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = FileStore(vault: VaultHandle(url: root))

    try store.createNote(path: "notes/Gone.md", text: "# Gone\n")
    let trashed = try store.moveToTrash(path: "notes/Gone.md")
    checkEqual(trashed, ".trash/notes/Gone.md", "trash keeps the folder")
    check(!store.exists(path: "notes/Gone.md"), "the note left its old place")
    checkEqual(try store.read(path: ".trash/notes/Gone.md").text, "# Gone\n",
               "the bytes move with it")
    checkEqual(try store.trashedItems().count, 1, "the trash lists the note")
    checkEqual(try store.trashedItems().first?.title, "Gone", "trash item shows the name")
    checkEqual(try store.trashedItems().first?.originalPath, "notes/Gone.md",
               "the original path is remembered")

    let restored = try store.restore(TrashItem(path: trashed,
                                               originalPath: "notes/Gone.md",
                                               deletedAt: nil))
    checkEqual(restored, "notes/Gone.md", "restore puts it back")
    checkEqual(try store.read(path: "notes/Gone.md").text, "# Gone\n",
               "restored note keeps its text")
    checkEqual(try store.trashedItems().count, 0, "the trash is empty again")

    // A name that was taken in the meantime must not be overwritten.
    try store.createNote(path: "a.md", text: "old")
    let trashedA = try store.moveToTrash(path: "a.md")
    try store.createNote(path: "a.md", text: "new")
    let back = try store.restore(TrashItem(path: trashedA, originalPath: "a.md", deletedAt: nil))
    checkEqual(back, "a 2.md", "restore numbers a taken name")
    checkEqual(try store.read(path: "a.md").text, "new", "the newer note survives")
    checkEqual(try store.read(path: "a 2.md").text, "old", "the restored note survives")

    // Deleting twice keeps both copies.
    try store.createNote(path: "b.md", text: "one")
    try store.moveToTrash(path: "b.md")
    try store.createNote(path: "b.md", text: "two")
    let secondTrash = try store.moveToTrash(path: "b.md")
    check(secondTrash != ".trash/b.md", "a second delete gets its own slot")

    try store.emptyTrash()
    checkEqual(try store.trashedItems().count, 0, "empty trash removes everything")
}

// MARK: - Wikilink autocomplete

do {
    let open = WikilinkEditor.context(in: "see [[Read", caret: 10)
    checkEqual(open?.query, "Read", "query is what was typed after [[")
    checkEqual(open?.replaceRange, NSRange(location: 4, length: 6), "replace range covers [[ and the query")

    checkEqual(WikilinkEditor.context(in: "[[Welcome]]", caret: 6)?.query, "Welc",
               "caret inside an open link still suggests")
    check(WikilinkEditor.context(in: "[[Welcome]]", caret: 11) == nil,
          "caret after the closing ]] suggests nothing")
    check(WikilinkEditor.context(in: "plain text", caret: 10) == nil,
          "no link, no suggestions")
    checkEqual(WikilinkEditor.context(in: "[[a]]\n[[b", caret: 9)?.query, "b",
               "a link on the previous line does not leak")
    checkEqual(WikilinkEditor.context(in: "[[", caret: 2)?.query, "",
               "an empty link offers every title")

    if let context = WikilinkEditor.context(in: "see [[Read", caret: 10) {
        let completed = WikilinkEditor.completing(text: "see [[Read", context: context,
                                                  title: "Reading List")
        checkEqual(completed.text, "see [[Reading List]]", "a pick closes the link")
        checkEqual(completed.caret, 20, "caret lands after the closing ]]")
    } else {
        check(false, "context found for a partially typed link")
    }

    checkEqual(WikilinkEditor.matches(["Welcome", "Shared Reading", "Reading List"], query: "read"),
               ["Reading List", "Shared Reading"],
               "a prefix match comes before a contains match")
    checkEqual(WikilinkEditor.matches(["Welcome", "Shared"], query: "").count, 2,
               "an empty query lists titles")
    checkEqual(WikilinkEditor.matches(["Welcome", "Shared"], query: "zzz").count, 0,
               "no match, no suggestions")
}

// MARK: - Bookmarks

do {
    let defaults = UserDefaults(suiteName: "levee.probe.\(UUID().uuidString)")!
    let store = BookmarkStore(defaults: defaults, key: "vault")
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("levee-bookmark-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    check(!store.hasStoredVault, "no bookmark before saving")
    do {
        try store.save(root)
        check(store.hasStoredVault, "bookmark stored")
        let resolved = try store.load()
        checkEqual(resolved?.standardizedFileURL.path, root.standardizedFileURL.path,
                   "bookmark resolves back to the folder")
    } catch {
        check(false, "bookmark round trip failed: \(error)")
    }
    store.clear()
    check(!store.hasStoredVault, "bookmark cleared")
}

print("")
print(failures == 0
      ? "OK  \(checks) checks passed"
      : "FAILED  \(failures) of \(checks) checks failed")
exit(failures == 0 ? 0 : 1)
