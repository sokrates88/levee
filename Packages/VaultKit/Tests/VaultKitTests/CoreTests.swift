import XCTest
@testable import VaultKit

final class RoundTripTests: XCTestCase {

    /// Every fixture must survive decode → encode byte for byte. This is the
    /// guard behind requirement 4: a file may never be rewritten lossily.
    func testFixturesAreByteFaithful() throws {
        let directory = URL(fileURLWithPath: #file)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
        let files = try FileManager.default.contentsOfDirectory(at: directory,
                                                                includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "md" }
        XCTAssertGreaterThan(files.count, 2, "fixtures missing — nothing was verified")

        for file in files {
            let data = try Data(contentsOf: file)
            let document = MarkdownDocument.decode(data)
            XCTAssertNotNil(document, "could not decode \(file.lastPathComponent)")
            XCTAssertEqual(document?.encoded(), data,
                           "round trip changed bytes in \(file.lastPathComponent)")
        }
    }

    func testUTF8BOMRoundTrip() {
        let data = Data([0xEF, 0xBB, 0xBF]) + Data("# Titel\n".utf8)
        let document = MarkdownDocument.decode(data)
        XCTAssertEqual(document?.hadByteOrderMark, true)
        XCTAssertEqual(document?.encoded(), data)
    }

    func testCRLFRoundTrip() {
        let data = Data("# A\r\n\r\nText\r\n".utf8)
        let document = MarkdownDocument.decode(data)
        XCTAssertEqual(document?.lineEnding, "\r\n")
        XCTAssertEqual(document?.encoded(), data)
    }

    func testDetectsLineEnding() {
        XCTAssertEqual(MarkdownDocument.detectLineEnding(in: "a\r\nb"), "\r\n")
        XCTAssertEqual(MarkdownDocument.detectLineEnding(in: "a\nb"), "\n")
        XCTAssertEqual(MarkdownDocument.detectLineEnding(in: "a\rb"), "\r")
        XCTAssertEqual(MarkdownDocument.detectLineEnding(in: "plain"), "\n")
    }

    func testDifferenceReporting() {
        XCTAssertNil(MarkdownDocument.firstDifference(Data("a".utf8), Data("a".utf8)))
        XCTAssertNotNil(MarkdownDocument.firstDifference(Data("a".utf8), Data("b".utf8)))
    }
}

final class WikilinkTests: XCTestCase {

    func testParsesAllForms() {
        let links = Wikilinks.parseAll(in: "See [[Note]], [[Note#Heading]] and [[Note#H|Alias]].")
        XCTAssertEqual(links.count, 3)
        XCTAssertEqual(links[0].target, "Note")
        XCTAssertNil(links[0].heading)
        XCTAssertEqual(links[1].heading, "Heading")
        XCTAssertEqual(links[2].alias, "Alias")
        XCTAssertEqual(links[2].displayText, "Alias")
    }

    func testEmptyTargetIsDropped() {
        XCTAssertTrue(Wikilinks.parseAll(in: "[[]] [[  ]]").isEmpty)
    }

    func testNoteKeyStripsExtension() {
        XCTAssertEqual(Wikilinks.noteKey("Notes/Aurora.md"), "Notes/Aurora")
        XCTAssertEqual(Wikilinks.noteKey("Notes/Aurora"), "Notes/Aurora")
    }

    func testAliasMayContainHash() {
        let parts = Wikilinks.parseInner("Note|C# Grundlagen")
        XCTAssertEqual(parts.target, "Note")
        XCTAssertEqual(parts.alias, "C# Grundlagen")
    }
}

final class VaultPathTests: XCTestCase {

    func testNormalize() {
        XCTAssertEqual(VaultPath.normalize("a/./b/../c"), "a/c")
        XCTAssertEqual(VaultPath.normalize("/a//b/"), "/a/b")
        XCTAssertEqual(VaultPath.normalize("../x"), "../x")
    }

    func testResolveRelativeToNote() {
        XCTAssertEqual(VaultPath.resolve("attachments/a.png", relativeTo: "notes/n.md"),
                       "notes/attachments/a.png")
        XCTAssertEqual(VaultPath.resolve("../img/a.png", relativeTo: "notes/n.md"), "img/a.png")
        XCTAssertEqual(VaultPath.resolve("a%20b.png", relativeTo: "n.md"), "a b.png")
        XCTAssertEqual(VaultPath.resolve("vault/root.png", relativeTo: "n.md"), "vault/root.png")
    }

    func testLinkGeneration() {
        XCTAssertEqual(VaultPath.link(from: "notes/n.md", to: "notes/attachments/a.png"),
                       "attachments/a.png")
        XCTAssertEqual(VaultPath.link(from: "notes/n.md", to: "img/a.png"), "../img/a.png")
        XCTAssertEqual(VaultPath.link(from: "n.md", to: "img/a.png", style: .fileNameOnly), "a.png")
    }

    func testExtensionHelpers() {
        XCTAssertTrue(VaultPath.isMarkdown("a/b.MD"))
        XCTAssertTrue(VaultPath.isImage("a/b.PNG"))
        XCTAssertFalse(VaultPath.isImage("a/b.txt"))
    }
}

final class AttachmentTests: XCTestCase {

    private var date: Date {
        var components = DateComponents()
        components.year = 2026
        components.month = 12
        components.day = 6
        components.hour = 10
        components.minute = 15
        components.second = 0
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar.date(from: components)!
    }

    func testNaming() {
        let name = Attachments.fileName(originalName: "Mein Foto (1).PNG",
                                        fileExtension: "png",
                                        date: date,
                                        timeZone: TimeZone(identifier: "Europe/Berlin")!)
        XCTAssertEqual(name, "20261206-101500-mein-foto-1.png")
    }

    func testCollisionSuffix() {
        let existing: Set<String> = ["20261206-101500-foto.jpg"]
        let name = Attachments.fileName(originalName: "foto.jpeg",
                                        fileExtension: "jpeg",
                                        date: date,
                                        timeZone: TimeZone(identifier: "Europe/Berlin")!,
                                        existing: existing)
        XCTAssertEqual(name, "20261206-101500-foto-2.jpg")
    }

    func testEmbedForms() {
        XCTAssertEqual(Attachments.obsidianEmbed(path: "attachments/a.png"), "![[attachments/a.png]]")
        XCTAssertEqual(Attachments.obsidianEmbed(path: "attachments/a.png", width: 300),
                       "![[attachments/a.png|300]]")
        XCTAssertEqual(Attachments.markdownImage(alt: "A", path: "attachments/a b.png"),
                       "![A](<attachments/a b.png>)")
    }

    func testVaultPath() {
        XCTAssertEqual(Attachments.vaultPath(fileName: "a.png"), "attachments/a.png")
        XCTAssertEqual(Attachments.vaultPath(folder: "/media/", fileName: "a.png"), "media/a.png")
    }
}
