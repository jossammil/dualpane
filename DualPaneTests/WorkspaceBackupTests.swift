import SwiftData
import XCTest
@testable import DualPane

@MainActor
final class WorkspaceBackupTests: XCTestCase {
    private func makeWorkspace() -> Workspace {
        Workspace(
            name: "Research",
            createdAt: Date(timeIntervalSince1970: 1_000_000),
            updatedAt: Date(timeIntervalSince1970: 2_000_000),
            lastOpenedAt: Date(timeIntervalSince1970: 3_000_000),
            splitFraction: 0.4,
            usesEdgeToEdge: true,
            paneA: PaneState(contentType: .notes, webURLString: "https://example.com/a?b=c", noteText: "Línea 1\n“Quoted” ✅"),
            paneB: PaneState(contentType: .pdf, pdfBookmarkData: Data([1, 2, 3]), pdfLastKnownFilename: "Report.pdf", pdfLastPageIndex: 11)
        )
    }

    func testBackupRoundTripKeepsContentButNotFilePermissions() throws {
        let original = makeWorkspace()
        let data = try WorkspaceBackup(workspaces: [original]).encoded()
        let restored = try XCTUnwrap(WorkspaceBackup(data: data).makeWorkspaces().first)

        XCTAssertNotEqual(restored.id, original.id)
        XCTAssertNotEqual(restored.paneA.id, original.paneA.id)
        XCTAssertEqual(restored.name, "Research")
        XCTAssertEqual(restored.lastOpenedAt, original.lastOpenedAt)
        XCTAssertEqual(restored.splitFraction, 0.4)
        XCTAssertTrue(restored.usesEdgeToEdge)
        XCTAssertEqual(restored.paneA.contentType, .notes)
        XCTAssertEqual(restored.paneA.noteText, "Línea 1\n“Quoted” ✅")
        XCTAssertEqual(restored.paneA.webURLString, "https://example.com/a?b=c")
        XCTAssertEqual(restored.paneB.pdfLastKnownFilename, "Report.pdf")
        XCTAssertEqual(restored.paneB.pdfLastPageIndex, 11)
        XCTAssertNil(restored.paneB.pdfBookmarkData)
    }

    func testRestoreAddsWithoutChangingExistingWorkspaces() throws {
        let container = try ModelContainer(
            for: Schema([Workspace.self, PaneState.self]),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        let context = container.mainContext
        let original = makeWorkspace()
        context.insert(original)
        let backup = WorkspaceBackup(workspaces: [original])
        original.name = "Renamed since"

        backup.makeWorkspaces().forEach(context.insert)
        try context.save()

        let names = try context.fetch(FetchDescriptor<Workspace>()).map(\.name)
        XCTAssertEqual(Set(names), ["Renamed since", "Research"])
    }

    func testRejectsOtherFilesAndNewerBackups() throws {
        XCTAssertThrowsError(try WorkspaceBackup(data: Data(#"{"hello": 1}"#.utf8))) {
            XCTAssertEqual($0 as? WorkspaceBackup.RestoreError, .notABackup)
        }
        XCTAssertThrowsError(try WorkspaceBackup(data: Data(#"{"format": "dualpane-backup", "version": 99}"#.utf8))) {
            XCTAssertEqual($0 as? WorkspaceBackup.RestoreError, .newerVersion)
        }
    }
}
