import XCTest
@testable import DualPane

@MainActor
final class NoteEditorModelTests: XCTestCase {
    private var directory: URL!
    private var fileURL: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appending(path: "Note.md")
        try write("Original")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func write(_ text: String) throws { try Data(text.utf8).write(to: fileURL, options: .atomic) }
    private func fileText() throws -> String { try String(contentsOf: fileURL, encoding: .utf8) }

    private func openEditor(pane: PaneState) async -> NoteEditorModel {
        let editor = NoteEditorModel(key: .file(.directURL(fileURL)))
        editor.attach(pane)
        await editor.refresh()
        return editor
    }

    func testTypingReachesTheFileByItself() async throws {
        let editor = await openEditor(pane: PaneState(contentType: .notes, noteStorageKind: .linkedFile))
        XCTAssertEqual(editor.text, "Original")

        editor.text = "Typed"
        XCTAssertTrue(editor.hasUnsavedText)
        try await Task.sleep(for: .seconds(1.5))

        XCTAssertEqual(try fileText(), "Typed")
        XCTAssertFalse(editor.hasUnsavedText)
        XCTAssertEqual(editor.status, .saved)
    }

    func testTypingWhileSavingIsSavedToo() async throws {
        let pane = PaneState(contentType: .notes, noteStorageKind: .linkedFile)
        let editor = await openEditor(pane: pane)
        editor.text = "First"
        let flush = Task { await editor.flush() }
        await Task.yield()
        editor.text = "First and second"
        await flush.value
        await editor.flush()

        XCTAssertEqual(try fileText(), "First and second")
        XCTAssertNil(pane.noteDraftText)
    }

    func testChangeFromAnotherAppIsShownWhenNothingIsUnsaved() async throws {
        let editor = await openEditor(pane: PaneState(contentType: .notes, noteStorageKind: .linkedFile))
        try write("From Obsidian")
        await editor.refresh()

        XCTAssertEqual(editor.text, "From Obsidian")
        XCTAssertNil(editor.conflict)
    }

    func testConflictKeepsBothVersionsUntilOneIsChosen() async throws {
        let pane = PaneState(contentType: .notes, noteStorageKind: .linkedFile)
        let editor = await openEditor(pane: pane)
        try write("From Obsidian")
        editor.text = "From DualPane"
        await editor.flush()

        XCTAssertEqual(editor.status, .conflict)
        XCTAssertEqual(editor.text, "From DualPane")
        XCTAssertEqual(pane.noteDraftText, "From DualPane")
        XCTAssertEqual(try fileText(), "From Obsidian")

        await editor.overwriteFile()
        XCTAssertEqual(try fileText(), "From DualPane")
        XCTAssertNil(editor.conflict)
        XCTAssertNil(pane.noteDraftText)
    }

    func testChoosingTheOtherVersionDropsTheDraft() async throws {
        let pane = PaneState(contentType: .notes, noteStorageKind: .linkedFile)
        let editor = await openEditor(pane: pane)
        try write("From Obsidian")
        editor.text = "From DualPane"
        await editor.flush()
        await editor.reloadFromFile()

        XCTAssertEqual(editor.text, "From Obsidian")
        XCTAssertEqual(editor.status, .saved)
        XCTAssertNil(pane.noteDraftText)
    }

    func testDraftFromAnInterruptedSessionIsSavedOnReopening() async throws {
        let pane = PaneState(contentType: .notes, noteStorageKind: .linkedFile)
        _ = await openEditor(pane: pane)
        pane.noteDraftText = "Typed just before DualPane closed"

        let reopened = await openEditor(pane: pane)
        XCTAssertEqual(reopened.text, "Typed just before DualPane closed")
        await reopened.flush()
        XCTAssertEqual(try fileText(), "Typed just before DualPane closed")
    }

    func testOldDraftDoesNotOverwriteANewerFile() async throws {
        let pane = PaneState(contentType: .notes, noteStorageKind: .linkedFile)
        _ = await openEditor(pane: pane)
        pane.noteDraftText = "Old draft"
        try write("Newer file")

        let reopened = await openEditor(pane: pane)
        await reopened.flush()
        XCTAssertEqual(reopened.status, .conflict)
        XCTAssertEqual(reopened.text, "Old draft")
        XCTAssertEqual(try fileText(), "Newer file")
    }

    func testFailedSaveKeepsTheTextAndCanBeRetried() async throws {
        let pane = PaneState(contentType: .notes, noteStorageKind: .linkedFile)
        let editor = await openEditor(pane: pane)
        let hidden = directory.appending(path: "Hidden.md")
        try FileManager.default.moveItem(at: fileURL, to: hidden)
        editor.text = "Typed while the file was gone"
        await editor.flush()

        guard case .failed = editor.status else { return XCTFail("Expected a failed save, got \(editor.status)") }
        XCTAssertEqual(pane.noteDraftText, "Typed while the file was gone")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        try FileManager.default.moveItem(at: hidden, to: fileURL)
        editor.retrySaving()
        await editor.flush()
        XCTAssertEqual(try fileText(), "Typed while the file was gone")
    }

    func testInternalNoteIsStoredInThePane() async {
        let pane = PaneState(contentType: .notes, noteText: "Before")
        let editor = NoteEditorModel(key: .internalNote(paneID: pane.id))
        editor.attach(pane)
        XCTAssertEqual(editor.text, "Before")

        editor.text = "After"
        editor.keepUnsavedText()
        XCTAssertEqual(pane.noteText, "After")
    }

    func testAppendAndRemoveLeaveTheRestOfTheNoteAlone() async throws {
        let editor = await openEditor(pane: PaneState(contentType: .notes, noteStorageKind: .linkedFile))
        let inserted = await editor.append("> Quote")
        XCTAssertEqual(try fileText(), "Original\n\n> Quote\n")

        editor.text += "More typing"
        let isRemoved = await editor.remove(try XCTUnwrap(inserted))
        XCTAssertTrue(isRemoved)
        XCTAssertEqual(try fileText(), "OriginalMore typing")
    }

    func testRemoveRefusesTextThatWasEdited() async throws {
        let editor = await openEditor(pane: PaneState(contentType: .notes, noteStorageKind: .linkedFile))
        let inserted = await editor.append("> Quote")
        editor.text = editor.text.replacingOccurrences(of: "Quote", with: "Changed")
        let isRemoved = await editor.remove(try XCTUnwrap(inserted))

        XCTAssertFalse(isRemoved)
        XCTAssertTrue(editor.text.contains("> Changed"))
    }
}
