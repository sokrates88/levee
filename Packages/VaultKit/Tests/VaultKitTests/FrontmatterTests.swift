import XCTest
@testable import VaultKit

final class FrontmatterTests: XCTestCase {

    private let sample = """
    ---
    title: Aurora
    # a human wrote this comment
    tags: [work, aurora]
    ---
    # Body

    Keep it small.
    """

    func testSplitFindsBlockAndKeepsBody() {
        let parts = Frontmatter.split(sample)
        XCTAssertTrue(parts.hadFrontmatter)
        XCTAssertEqual(parts.lines?.count, 3)
        XCTAssertEqual(parts.lines?.first, "title: Aurora")
        XCTAssertTrue(parts.body.hasPrefix("# Body"))
    }

    func testSettingExistingKeyPreservesComments() {
        let updated = Frontmatter.setting("title", to: "Aurora 2", in: sample)
        XCTAssertTrue(updated.contains("# a human wrote this comment"))
        XCTAssertTrue(updated.contains("title: Aurora 2"))
        XCTAssertTrue(updated.hasSuffix("# Body\n\nKeep it small."))
        XCTAssertEqual(updated.components(separatedBy: "---").count, 3)
    }

    func testSettingSameValueReturnsIdenticalText() {
        XCTAssertEqual(Frontmatter.setting("title", to: "Aurora", in: sample), sample)
    }

    func testAddingNewKeyAppendsAtEndOfBlock() {
        let updated = Frontmatter.setting("status", to: "active", in: sample)
        let lines = Frontmatter.split(updated).lines ?? []
        XCTAssertEqual(lines.last, "status: active")
        XCTAssertTrue(updated.hasSuffix("# Body\n\nKeep it small."))
    }

    func testRemovingKey() {
        let updated = Frontmatter.setting("tags", to: nil, in: sample)
        XCTAssertFalse(updated.contains("tags:"))
        XCTAssertTrue(updated.contains("title: Aurora"))
        XCTAssertTrue(updated.contains("# a human wrote this comment"))
    }

    func testCRLFIsPreserved() {
        let crlf = "---\r\ntitle: A\r\n---\r\nBody\r\n"
        let updated = Frontmatter.setting("title", to: "B", in: crlf)
        XCTAssertTrue(updated.contains("\r\n"))
        XCTAssertFalse(updated.replacingOccurrences(of: "\r\n", with: "").contains("\n"),
                       "no stray LF may be introduced into a CRLF file")
        XCTAssertTrue(updated.hasSuffix("Body\r\n"))
    }

    func testDocumentWithoutFrontmatterIsUnchangedWhenRemoving() {
        let plain = "# Hello\n\ntext\n"
        XCTAssertEqual(Frontmatter.setting("title", to: nil, in: plain), plain)
    }

    func testDocumentWithoutFrontmatterGetsBlock() {
        let plain = "# Hello\n"
        let updated = Frontmatter.setting("title", to: "Hello", in: plain)
        XCTAssertTrue(updated.hasPrefix("---\ntitle: Hello\n---\n# Hello"))
    }

    func testUnclosedFenceIsNotFrontmatter() {
        let broken = "---\ntitle: x\n"
        let parts = Frontmatter.split(broken)
        XCTAssertFalse(parts.hadFrontmatter)
        XCTAssertEqual(parts.body, broken)
    }
}
