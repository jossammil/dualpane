import Foundation
import XCTest
@testable import DualPane

final class NoteFileServiceTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DualPaneNotes-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: temporaryDirectory,
            withIntermediateDirectories: true
        )
    }

    override func tearDownWithError() throws {
        if let temporaryDirectory {
            try? FileManager.default.removeItem(at: temporaryDirectory)
        }
        temporaryDirectory = nil
    }

    func testSnapshotAndOverwriteRoundTripMarkdown() throws {
        let noteURL = temporaryDirectory.appendingPathComponent("Reading List.md")
        try Data("# First draft".utf8).write(to: noteURL)
        let reference = NoteFileReference.directURL(noteURL)

        let initial = try NoteFileService.snapshot(for: reference)
        XCTAssertEqual(initial.text, "# First draft")
        XCTAssertEqual(initial.displayName, "Reading List.md")

        let saved = try NoteFileService.overwrite("# Revised\n\n- One", at: reference)
        XCTAssertEqual(saved.text, "# Revised\n\n- One")
        XCTAssertNotEqual(saved.contentHash, initial.contentHash)
        XCTAssertEqual(try String(contentsOf: noteURL, encoding: .utf8), saved.text)
    }

    func testSessionDetectsExternalEditBeforeSaving() async throws {
        let noteURL = temporaryDirectory.appendingPathComponent("Shared.md")
        try Data("Original".utf8).write(to: noteURL)
        let reference = NoteFileReference.directURL(noteURL)
        let session = NoteFileSession(reference: reference)

        _ = try await session.open()
        try Data("Changed in Obsidian".utf8).write(to: noteURL, options: .atomic)

        let outcome = try await session.save("Changed in DualPane")
        guard case .conflict(let diskSnapshot) = outcome else {
            return XCTFail("Expected an external-change conflict")
        }
        XCTAssertEqual(diskSnapshot.text, "Changed in Obsidian")
        XCTAssertEqual(try String(contentsOf: noteURL, encoding: .utf8), "Changed in Obsidian")
    }

    func testOutOfDatePermissionIsRenewedInsteadOfRejected() throws {
        let originalURL = temporaryDirectory.appendingPathComponent("Before.md")
        let movedURL = temporaryDirectory.appendingPathComponent("After.md")
        try Data("Still here".utf8).write(to: originalURL)
        let bookmark = try NoteFileService.bookmark(for: originalURL)
        try FileManager.default.moveItem(at: originalURL, to: movedURL)

        let snapshot = try NoteFileService.snapshot(for: .bookmarkedFile(bookmark))

        XCTAssertEqual(snapshot.text, "Still here")
        XCTAssertEqual(snapshot.displayName, "After.md")
        let renewed = try XCTUnwrap(snapshot.renewedBookmarkData)
        XCTAssertNil(try NoteFileService.snapshot(for: .bookmarkedFile(renewed)).renewedBookmarkData)
    }

    func testVaultListingFindsMarkdownAndSkipsObsidianConfiguration() throws {
        let obsidianDirectory = temporaryDirectory.appendingPathComponent(".obsidian", isDirectory: true)
        let projectsDirectory = temporaryDirectory.appendingPathComponent("Projects", isDirectory: true)
        try FileManager.default.createDirectory(at: obsidianDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: projectsDirectory, withIntermediateDirectories: true)
        try Data("settings".utf8).write(to: obsidianDirectory.appendingPathComponent("plugin.md"))
        try Data("root".utf8).write(to: temporaryDirectory.appendingPathComponent("Home.md"))
        try Data("nested".utf8).write(to: projectsDirectory.appendingPathComponent("Plan.md"))
        try Data("ignored".utf8).write(to: temporaryDirectory.appendingPathComponent("Draft.txt"))

        let notes = try NoteFileService.listVaultNotes(at: temporaryDirectory)

        XCTAssertEqual(notes.map(\.relativePath), ["Home.md", "Projects/Plan.md"])
        XCTAssertEqual(notes.last?.displayName, "Plan")
        XCTAssertEqual(notes.last?.folderName, "Projects")
    }

    func testObsidianLinkPreservesVaultAndNestedNoteNames() throws {
        let url = try XCTUnwrap(
            ObsidianLinkBuilder.openNoteURL(
                vaultName: "My Research Vault",
                relativePath: "Cases/Smith & Jones.md"
            )
        )
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map {
            ($0.name, $0.value)
        })

        XCTAssertEqual(components.scheme, "obsidian")
        XCTAssertEqual(components.host, "open")
        XCTAssertEqual(query["vault"], "My Research Vault")
        XCTAssertEqual(query["file"], "Cases/Smith & Jones.md")
    }
}
