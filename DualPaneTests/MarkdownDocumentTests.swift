import XCTest
@testable import DualPane

final class MarkdownDocumentTests: XCTestCase {
    private func text(_ block: MarkdownDocument.Block) -> String { String(block.text.characters) }

    func testHeadingsParagraphsCodeAndRules() {
        let blocks = MarkdownDocument("# Title\n\nHello **bold**\n\n---\n\n```swift\nlet a = [[1]]\n```\n").blocks
        XCTAssertEqual(blocks.map(\.kind), [.heading(level: 1), .paragraph, .rule, .code])
        XCTAssertEqual(text(blocks[0]), "Title")
        XCTAssertEqual(text(blocks[1]), "Hello bold")
        XCTAssertEqual(text(blocks[3]), "let a = [[1]]")
        XCTAssertFalse(blocks[3].text.runs.contains { $0.link != nil })
        XCTAssertEqual(Set(blocks.map(\.id)).count, blocks.count)
    }

    func testListsTasksAndNesting() {
        let blocks = MarkdownDocument("- One\n  - Nested\n- [ ] To do\n- [x] Done\n\n3. Three\n4. Four\n").blocks
        XCTAssertEqual(blocks.map(text), ["One", "Nested", "To do", "Done", "Three", "Four"])
        XCTAssertEqual(blocks.map(\.marker), [
            .bullet, .bullet, .task(isDone: false), .task(isDone: true), .number(3), .number(4)
        ])
        XCTAssertEqual(blocks.map(\.listDepth), [1, 2, 1, 1, 1, 1])
    }

    func testSecondParagraphOfAListItemHasNoMarker() {
        let blocks = MarkdownDocument("- First\n\n  Second\n").blocks
        XCTAssertEqual(blocks.map(\.marker), [.bullet, nil])
        XCTAssertEqual(blocks.map(\.listDepth), [1, 1])
    }

    func testQuotesKeepTheirLineBreaks() {
        let blocks = MarkdownDocument("> Line one\n> Line two\n\nAfter").blocks
        XCTAssertEqual(blocks.map(\.quoteDepth), [1, 0])
        XCTAssertEqual(text(blocks[0]), "Line one\nLine two")
    }

    func testTablesKeepEmptyCells() throws {
        let blocks = MarkdownDocument("| A | B |\n|---|---|\n| 1 |  |\n| 2 | [[Note\\|N]] |\n").blocks
        XCTAssertEqual(blocks.count, 1)
        guard case .table(let rows) = try XCTUnwrap(blocks.first).kind else { return XCTFail("Expected a table") }
        XCTAssertEqual(rows.map { $0.map { String($0.characters) } }, [["A", "B"], ["1", ""], ["2", "N"]])
    }

    func testPropertiesAreHiddenButRulesAreNot() {
        XCTAssertEqual(MarkdownDocument("---\ntags: [a]\n---\nBody").blocks.map(text), ["Body"])
        XCTAssertEqual(MarkdownDocument.withoutProperties("---\nNo end"), "---\nNo end")
        XCTAssertEqual(MarkdownDocument.withoutProperties("Text\n---\nMore"), "Text\n---\nMore")
    }

    func testNoteLinks() throws {
        let block = try XCTUnwrap(MarkdownDocument(
            "See [[Plan]], [[Projects/Ideas & Plans#Next|ideas]], `[[code]]` and [web](https://example.com)."
        ).blocks.first)
        XCTAssertEqual(text(block), "See Plan, ideas, [[code]] and web.")
        let links = block.text.runs.compactMap(\.link)
        XCTAssertEqual(links.map(MarkdownDocument.wikilinkTarget(of:)), ["Plan", "Projects/Ideas & Plans", nil])
    }

    func testFindingLinkedNotes() {
        let notes = ["Archive/Old/Plan.md", "Work/Plan.md", "Café.md"].map { VaultNote(relativePath: $0, modificationDate: nil) }
        XCTAssertEqual(VaultNote.linked(as: "plan", in: notes)?.relativePath, "Work/Plan.md")
        XCTAssertEqual(VaultNote.linked(as: "Old/Plan", in: notes)?.relativePath, "Archive/Old/Plan.md")
        XCTAssertEqual(VaultNote.linked(as: "Cafe\u{301}", in: notes)?.relativePath, "Café.md")
        XCTAssertNil(VaultNote.linked(as: "lan", in: notes))
    }

    func testEmptyNoteHasNoBlocks() {
        XCTAssertTrue(MarkdownDocument("").blocks.isEmpty)
    }
}
