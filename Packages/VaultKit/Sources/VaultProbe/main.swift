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

print("")
print(failures == 0
      ? "OK  \(checks) checks passed"
      : "FAILED  \(failures) of \(checks) checks failed")
exit(failures == 0 ? 0 : 1)
