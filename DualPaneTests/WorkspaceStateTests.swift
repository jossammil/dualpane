import SwiftData
import XCTest
@testable import DualPane

@MainActor
final class WorkspaceStateTests: XCTestCase {
    func testDuplicateDeepCopiesRetainedPaneContent() {
        let paneA = PaneState(contentType: .notes, webURLString: "https://example.com", noteText: "Keep me")
        paneA.pdfLastKnownFilename = "Reference.pdf"
        paneA.noteStorageKind = .obsidianVault
        paneA.noteFileRelativePath = "Projects/Research.md"
        paneA.noteFileDisplayName = "Research.md"
        paneA.noteLastKnownContentHash = "abc123"
        let original = Workspace(name: "Research", splitFraction: 0.65, usesEdgeToEdge: true, paneA: paneA)

        let copy = original.duplicate()

        XCTAssertNotEqual(copy.id, original.id)
        XCTAssertNotEqual(copy.paneA.id, original.paneA.id)
        XCTAssertEqual(copy.name, "Research Copy")
        XCTAssertEqual(copy.splitFraction, 0.65)
        XCTAssertTrue(copy.usesEdgeToEdge)
        XCTAssertEqual(copy.paneA.noteText, "Keep me")
        XCTAssertEqual(copy.paneA.webURLString, "https://example.com")
        XCTAssertEqual(copy.paneA.pdfLastKnownFilename, "Reference.pdf")
        XCTAssertEqual(copy.paneA.noteStorageKind, .obsidianVault)
        XCTAssertEqual(copy.paneA.noteFileRelativePath, "Projects/Research.md")
        XCTAssertEqual(copy.paneA.noteFileDisplayName, "Research.md")
        XCTAssertEqual(copy.paneA.noteLastKnownContentHash, "abc123")
    }

    func testSwitchingTypeRetainsOtherTypeState() {
        let pane = PaneState(
            contentType: .notes,
            webURLString: "https://example.com",
            noteText: "Notes",
            pdfLastKnownFilename: "File.pdf"
        )

        pane.contentType = .web
        pane.contentType = .pdf

        XCTAssertEqual(pane.noteText, "Notes")
        XCTAssertEqual(pane.webURLString, "https://example.com")
        XCTAssertEqual(pane.pdfLastKnownFilename, "File.pdf")
    }

    func testOpeningAPDFKeepsTheWebPagesTitle() {
        let pane = PaneState(contentType: .web, displayTitle: "Example", webURLString: "https://example.com")
        pane.showPDF(bookmarkData: nil, storedFileName: "Paper.pdf", name: "Paper.pdf")
        pane.pdfLastPageIndex = 4
        XCTAssertEqual(pane.headerTitle, "Paper.pdf")

        pane.contentType = .web
        XCTAssertEqual(pane.headerTitle, "Example")

        pane.showPDF(bookmarkData: nil, storedFileName: "Paper.pdf", name: "Paper.pdf")
        XCTAssertEqual(pane.pdfLastPageIndex, 4, "The same PDF reopens at its page")
        pane.showPDF(bookmarkData: nil, storedFileName: "Other.pdf", name: "Other.pdf")
        XCTAssertNil(pane.pdfLastPageIndex)
    }

    func testWorkspacePersistsInMemoryContainer() throws {
        let schema = Schema([Workspace.self, PaneState.self])
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = container.mainContext

        let workspace = Workspace(name: "Saved")
        workspace.paneA.contentType = .notes
        workspace.paneA.noteText = "Persistent text"
        context.insert(workspace)
        try context.save()

        let fetched = try context.fetch(FetchDescriptor<Workspace>())
        XCTAssertEqual(fetched.count, 1)
        XCTAssertEqual(fetched.first?.name, "Saved")
        XCTAssertEqual(fetched.first?.paneA.noteText, "Persistent text")
    }
}
