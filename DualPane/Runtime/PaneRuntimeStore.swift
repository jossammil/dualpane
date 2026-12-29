import Combine
import Foundation
import UIKit

/// A file the user chose, read once to make sure it's a usable note.
struct PickedNoteFile: Sendable {
    let bookmarkData: Data
    let path: String
    let snapshot: NoteFileSnapshot

    static func read(from url: URL) async throws -> PickedNoteFile {
        try await Task.detached(priority: .userInitiated) {
            let bookmarkData = try NoteFileService.bookmark(for: url)
            let reference = NoteFileReference.bookmarkedFile(bookmarkData)
            return PickedNoteFile(
                bookmarkData: bookmarkData,
                path: try NoteFileService.filePath(for: reference),
                snapshot: try NoteFileService.snapshot(for: reference)
            )
        }.value
    }
}

/// Keeps the live parts of panes (web pages and note editors) independent of the views showing them.
@MainActor
final class PaneRuntimeStore: ObservableObject {
    /// Two are on screen; the others make switching back to recent workspaces instant.
    static let maximumLiveWebPages = 4

    private let vaultStore: NoteVaultStore
    private var webControllers: [UUID: WebViewController] = [:]
    private var webControllerOrder: [UUID] = []
    private var suspendedWebPages: [UUID: Any] = [:]
    private var noteEditors: [NoteDocumentKey: NoteEditorModel] = [:]
    private var noteEditorKeys: [UUID: NoteDocumentKey] = [:]
    private var memoryWarning: AnyCancellable?

    init(vaultStore: NoteVaultStore) {
        self.vaultStore = vaultStore
        memoryWarning = NotificationCenter.default
            .publisher(for: UIApplication.didReceiveMemoryWarningNotification)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.suspendWebPages(keeping: 0) }
            }
    }

    // MARK: Web pages

    var liveWebPageCount: Int { webControllers.count }

    func webController(for paneID: UUID) -> WebViewController {
        webControllerOrder.removeAll { $0 == paneID }
        webControllerOrder.append(paneID)
        if let existing = webControllers[paneID] {
            return existing
        }
        let controller = WebViewController(restoring: suspendedWebPages.removeValue(forKey: paneID))
        webControllers[paneID] = controller
        suspendWebPages(keeping: Self.maximumLiveWebPages)
        return controller
    }

    /// Frees the least recently used pages. They reopen where they were, with their history.
    private func suspendWebPages(keeping limit: Int) {
        for paneID in webControllerOrder where webControllers.count > limit {
            guard let controller = webControllers[paneID], !controller.isOnScreen,
                  paneID != webControllerOrder.last else { continue }
            suspendedWebPages[paneID] = controller.webView.interactionState
            webControllers[paneID] = nil
        }
        webControllerOrder.removeAll { webControllers[$0] == nil }
    }

    func closeWebPage(for paneID: UUID) {
        webControllers.removeValue(forKey: paneID)?.stop()
        webControllerOrder.removeAll { $0 == paneID }
        suspendedWebPages[paneID] = nil
    }

    // MARK: Notes

    func noteEditor(for pane: PaneState) -> NoteEditorModel {
        let key = noteKey(for: pane)
        if let currentKey = noteEditorKeys[pane.id], currentKey != key {
            releaseNoteEditor(forPaneID: pane.id)
        }
        let editor = noteEditor(for: key)
        noteEditorKeys[pane.id] = key
        editor.attach(pane)
        return editor
    }

    /// The editor of a vault note's pane, or a separate one if no pane has it open.
    func noteEditor(forVaultNoteAt relativePath: String) -> NoteEditorModel? {
        vaultStore.folderBookmarkData.map {
            let key = NoteDocumentKey.file(.obsidianVault(folderBookmarkData: $0, relativePath: relativePath))
            return noteEditors[key] ?? NoteEditorModel(key: key)
        }
    }

    private func noteEditor(for key: NoteDocumentKey) -> NoteEditorModel {
        if let existing = noteEditors[key] { return existing }
        let editor = NoteEditorModel(key: key)
        editor.bookmarkRenewed = { [weak self] old, new in self?.replaceBookmark(old, with: new) }
        noteEditors[key] = editor
        return editor
    }

    private func noteKey(for pane: PaneState) -> NoteDocumentKey {
        switch pane.noteStorageKind {
        case .internalNote:
            return .internalNote(paneID: pane.id)
        case .linkedFile:
            return pane.noteFileBookmarkData.map { .file(.bookmarkedFile($0)) } ?? .missingFile(paneID: pane.id)
        case .obsidianVault:
            guard let relativePath = pane.noteFileRelativePath,
                  let vaultBookmark = vaultBookmark(for: pane) else {
                return .missingFile(paneID: pane.id)
            }
            return .file(.obsidianVault(folderBookmarkData: vaultBookmark, relativePath: relativePath))
        }
    }

    /// A note keeps using its own vault when another one is connected. If the same vault was
    /// connected again, the newer permission is the one that works.
    private func vaultBookmark(for pane: PaneState) -> Data? {
        if let ownVault = pane.noteVaultName, ownVault != vaultStore.vaultName {
            return pane.noteVaultBookmarkData
        }
        return vaultStore.folderBookmarkData ?? pane.noteVaultBookmarkData
    }

    private func releaseNoteEditor(forPaneID paneID: UUID) {
        guard let key = noteEditorKeys.removeValue(forKey: paneID), let editor = noteEditors[key] else { return }
        editor.detach(paneID: paneID)
        removeNoteEditorIfUnused(editor, key: key)
    }

    private func removeNoteEditorIfUnused(_ editor: NoteEditorModel, key: NoteDocumentKey) {
        guard !editor.isInUse else { return }
        noteEditors[key] = nil
        if editor.isLinked, editor.hasUnsavedText { Task { await editor.flush() } }
    }

    private func replaceBookmark(_ old: Data, with new: Data) {
        vaultStore.renewBookmark(old, with: new)
        var renewedKeys: [NoteDocumentKey: NoteDocumentKey] = [:]
        for (key, editor) in noteEditors {
            editor.replaceBookmark(old, with: new)
            renewedKeys[key] = editor.key
        }
        noteEditors = Dictionary(noteEditors.values.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        noteEditorKeys = noteEditorKeys.mapValues { renewedKeys[$0] ?? $0 }
    }

    /// Links a file the user picked to a pane.
    func openNoteFile(_ file: PickedNoteFile, in pane: PaneState) async {
        let sharedBookmark = await bookmarkAlreadyInUse(forPath: file.path)
        await noteEditor(for: pane).flush()
        pane.attachLinkedNote(bookmarkData: sharedBookmark ?? file.bookmarkData, snapshot: file.snapshot)
    }

    /// Picking the same file twice gives two different bookmarks. Reusing the first one lets both
    /// panes share an editor.
    private func bookmarkAlreadyInUse(forPath path: String) async -> Data? {
        let bookmarks = noteEditors.keys.compactMap { key -> Data? in
            if case .file(.bookmarkedFile(let data)) = key { data } else { nil }
        }
        return await Task.detached {
            bookmarks.first { (try? NoteFileService.filePath(for: .bookmarkedFile($0))) == path }
        }.value
    }

    func openVaultNote(at relativePath: String, in pane: PaneState) async throws {
        guard let vaultBookmark = vaultStore.folderBookmarkData else { throw NoteFileError.missingBookmark }
        let snapshot = try await Task.detached(priority: .userInitiated) {
            try NoteFileService.snapshot(
                for: .obsidianVault(folderBookmarkData: vaultBookmark, relativePath: relativePath)
            )
        }.value
        await noteEditor(for: pane).flush()
        pane.attachVaultNote(
            relativePath: relativePath,
            vaultBookmarkData: snapshot.renewedBookmarkData ?? vaultBookmark,
            vaultName: vaultStore.vaultName,
            snapshot: snapshot
        )
        if let renewed = snapshot.renewedBookmarkData { replaceBookmark(vaultBookmark, with: renewed) }
    }

    /// Stops using the linked file and keeps its current text in DualPane.
    func makeInternalCopy(in pane: PaneState) {
        pane.detachNoteAsInternalCopy(text: noteEditor(for: pane).text)
    }

    func showEarlierNote(in pane: PaneState) async {
        await noteEditor(for: pane).flush()
        pane.restoreInternalNote()
        noteEditor(for: pane).reloadInternalNote()
    }

    /// Puts everything that's still being typed into the panes, without waiting for any file.
    func keepUnsavedNotes() {
        noteEditors.values.forEach { $0.keepUnsavedText() }
    }

    /// Saves everything that's still being typed. Call before DualPane may be closed.
    func flushNotes() async {
        for editor in noteEditors.values where editor.hasUnsavedText {
            await editor.flush()
        }
    }

    // MARK: Cleanup

    /// Call before deleting a pane, so nothing writes to it afterwards.
    func forget(_ pane: PaneState) {
        closeWebPage(for: pane.id)
        releaseNoteEditor(forPaneID: pane.id)
    }
}
