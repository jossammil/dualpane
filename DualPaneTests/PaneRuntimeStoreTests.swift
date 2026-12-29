import XCTest
@testable import DualPane

@MainActor
final class PaneRuntimeStoreTests: XCTestCase {
    private var vaultURL: URL!
    private var vaultStore: NoteVaultStore!
    private var store: PaneRuntimeStore!

    override func setUp() async throws {
        vaultURL = FileManager.default.temporaryDirectory.appending(path: "Vault-\(UUID().uuidString)")
        try makeVault(at: vaultURL, notes: ["Home.md": "Home", "Projects/Plan.md": "Plan"])
        vaultStore = NoteVaultStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        store = PaneRuntimeStore(vaultStore: vaultStore)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: vaultURL)
    }

    private func makeVault(at url: URL, notes: [String: String]) throws {
        try FileManager.default.createDirectory(at: url.appending(path: ".obsidian"), withIntermediateDirectories: true)
        for (path, text) in notes {
            let noteURL = url.appending(path: path)
            try FileManager.default.createDirectory(at: noteURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: noteURL)
        }
    }

    func testOnlyAFewWebPagesStayInMemory() {
        let paneIDs = (0..<10).map { _ in UUID() }
        for paneID in paneIDs { _ = store.webController(for: paneID) }
        XCTAssertEqual(store.liveWebPageCount, PaneRuntimeStore.maximumLiveWebPages)

        let newest = store.webController(for: paneIDs[9])
        XCTAssertTrue(newest === store.webController(for: paneIDs[9]), "A recent page must not be rebuilt")
    }

    func testPanesShowingTheSameVaultNoteShareOneEditor() async throws {
        try vaultStore.connect(to: vaultURL)
        let first = PaneState(), second = PaneState()
        try await store.openVaultNote(at: "Home.md", in: first)
        try await store.openVaultNote(at: "Home.md", in: second)

        XCTAssertTrue(store.noteEditor(for: first) === store.noteEditor(for: second))
    }

    func testPickingTheSameFileTwiceSharesOneEditor() async throws {
        let fileURL = vaultURL.appending(path: "Home.md")
        let first = PaneState(), second = PaneState()
        await store.openNoteFile(try await PickedNoteFile.read(from: fileURL), in: first)
        _ = store.noteEditor(for: first)
        await store.openNoteFile(try await PickedNoteFile.read(from: fileURL), in: second)

        XCTAssertTrue(store.noteEditor(for: first) === store.noteEditor(for: second))
    }

    func testConnectingAnotherVaultDoesNotRedirectANote() async throws {
        let otherVault = vaultURL.appendingPathExtension("other")
        try makeVault(at: otherVault, notes: ["Home.md": "Other home"])
        defer { try? FileManager.default.removeItem(at: otherVault) }

        try vaultStore.connect(to: vaultURL)
        let pane = PaneState()
        try await store.openVaultNote(at: "Home.md", in: pane)
        try vaultStore.connect(to: otherVault)

        let editor = store.noteEditor(for: pane)
        await editor.refresh()
        XCTAssertEqual(editor.text, "Home")
    }

    func testRestoredNoteWaitsForItsOwnVault() throws {
        let pane = PaneState(contentType: .notes, noteText: "Cached", noteStorageKind: .obsidianVault, noteFileRelativePath: "Home.md")
        pane.noteVaultName = "Some Other Vault"
        try vaultStore.connect(to: vaultURL)

        let editor = store.noteEditor(for: pane)
        XCTAssertEqual(editor.key, .missingFile(paneID: pane.id))
        XCTAssertEqual(editor.text, "Cached")
        XCTAssertFalse(editor.isEditable)
    }

    func testLinkingAFileKeepsTheEarlierNote() async throws {
        let pane = PaneState(contentType: .notes, noteText: "Written in DualPane")
        await store.openNoteFile(try await PickedNoteFile.read(from: vaultURL.appending(path: "Home.md")), in: pane)
        XCTAssertEqual(pane.noteText, "Home")

        await store.showEarlierNote(in: pane)
        XCTAssertEqual(pane.noteStorageKind, .internalNote)
        XCTAssertEqual(store.noteEditor(for: pane).text, "Written in DualPane")
        XCTAssertEqual(try String(contentsOf: vaultURL.appending(path: "Home.md"), encoding: .utf8), "Home")
    }

    func testUnsavedTypingIsSavedWhenAnotherNoteOpens() async throws {
        try vaultStore.connect(to: vaultURL)
        let pane = PaneState()
        try await store.openVaultNote(at: "Home.md", in: pane)
        let editor = store.noteEditor(for: pane)
        await editor.refresh()
        editor.text = "Home, edited"
        try await store.openVaultNote(at: "Projects/Plan.md", in: pane)

        XCTAssertEqual(try String(contentsOf: vaultURL.appending(path: "Home.md"), encoding: .utf8), "Home, edited")
        XCTAssertEqual(store.noteEditor(for: pane).text, "Plan")
    }
}
