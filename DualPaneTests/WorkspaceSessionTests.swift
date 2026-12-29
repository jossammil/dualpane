import XCTest
@testable import DualPane

@MainActor
final class WorkspaceSessionTests: XCTestCase {
    private var workspace: Workspace!
    private var session: WorkspaceSession!

    override func setUp() async throws {
        workspace = Workspace()
        let vaultStore = NoteVaultStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        session = WorkspaceSession(workspace: workspace, runtimes: PaneRuntimeStore(vaultStore: vaultStore))
    }

    private let capture = Capture(text: "Quoted", source: .pdf(fileName: "Paper.pdf", pages: "page 2"))

    private func waitForNotice() async throws {
        for _ in 0..<100 where session.notice == nil { try await Task.sleep(for: .milliseconds(20)) }
    }

    func testSwappingMovesPanesWithoutChangingThem() {
        let (first, second) = (workspace.paneA, workspace.paneB)
        session.maximizedPaneID = first.id
        session.swapPanes()

        XCTAssertEqual(workspace.paneA.id, second.id)
        XCTAssertEqual(workspace.paneB.id, first.id)
        XCTAssertEqual(session.maximizedPaneID, first.id)
        XCTAssertEqual(session.label(for: first), "Pane B")
    }

    func testOpeningInTheOtherPaneShowsBothPanes() throws {
        session.maximizedPaneID = workspace.paneA.id
        session.openInOtherPane(try XCTUnwrap(URL(string: "https://example.invalid/page")), from: workspace.paneA.id)

        XCTAssertNil(session.maximizedPaneID)
        XCTAssertEqual(workspace.paneB.contentType, .web)
        XCTAssertEqual(workspace.paneB.webURLString, "https://example.invalid/page")
        XCTAssertEqual(workspace.paneA.contentType, .empty)
    }

    func testNoteLinksNeverReplaceAPDFOrNote() throws {
        let url = try XCTUnwrap(URL(string: "https://example.invalid"))
        workspace.paneB.contentType = .pdf
        XCTAssertFalse(session.openLinkFromNote(url, in: workspace.paneA))
        XCTAssertEqual(workspace.paneB.contentType, .pdf)

        workspace.paneB.contentType = .empty
        XCTAssertTrue(session.openLinkFromNote(url, in: workspace.paneA))
        XCTAssertEqual(workspace.paneB.contentType, .web)
    }

    func testCaptureGoesToTheOtherNoteAndCanBeUndone() async throws {
        workspace.paneB.contentType = .notes
        workspace.paneB.noteText = "Mine"
        session.capture(capture, from: workspace.paneA, withComment: false)
        try await waitForNotice()

        XCTAssertTrue(workspace.paneB.noteText.hasPrefix("Mine\n\n> Quoted\n\nSource: Paper.pdf, page 2 · "))

        let undo = try XCTUnwrap(session.notice?.action)
        session.notice = nil
        undo.perform()
        try await waitForNotice()
        XCTAssertEqual(workspace.paneB.noteText, "Mine")
    }

    func testCaptureAsksWhenTheOtherPaneIsNotANote() async throws {
        workspace.paneB.contentType = .web
        session.capture(capture, from: workspace.paneA, withComment: false)
        let pending = try XCTUnwrap(session.captureNeedingNote)
        XCTAssertNil(session.notice)

        session.deliverToOtherPane(pending)
        try await waitForNotice()
        XCTAssertEqual(workspace.paneB.contentType, .notes)
        XCTAssertTrue(workspace.paneB.noteText.hasPrefix("> Quoted"))
    }

    func testDownloadedPDFIsOfferedToTheOtherPane() throws {
        session.downloadFinished("Paper.pdf", from: workspace.paneB.id)
        try XCTUnwrap(session.notice?.action).perform()
        XCTAssertEqual(workspace.paneA.contentType, .pdf)
        XCTAssertEqual(workspace.paneA.pdfStoredFileName, "Paper.pdf")

        session.downloadFinished("Data.zip", from: workspace.paneB.id)
        XCTAssertNil(session.notice?.action)
    }
}
