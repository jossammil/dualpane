import Foundation
import Observation

/// Identifies the document behind a notes pane. Panes with the same key share one editor.
enum NoteDocumentKey: Hashable {
    case internalNote(paneID: UUID)
    case file(NoteFileReference)
    /// A linked note whose permission is gone, for example after restoring a backup.
    case missingFile(paneID: UUID)

    var reference: NoteFileReference? {
        if case .file(let reference) = self { reference } else { nil }
    }
}

/// The live text of one note and everything needed to save it.
///
/// It belongs to `PaneRuntimeStore` rather than to a view, so rotating, swapping, maximizing or
/// closing a pane can't lose typing. Text that hasn't reached a linked file yet is also kept in
/// the pane's `noteDraftText`, so it survives the app being closed.
@MainActor
@Observable
final class NoteEditorModel {
    enum Status: Equatable {
        case idle
        case saving
        case saved
        case conflict
        case failed(String)
    }

    /// The text being edited. Setting it saves shortly after.
    var text: String {
        get { storedText }
        set {
            guard newValue != storedText else { return }
            storedText = newValue
            scheduleSave()
        }
    }

    private(set) var status = Status.idle
    private(set) var isLoading = false
    /// Why the linked file can't be used. Editing is off while this is set.
    private(set) var accessError: String?
    /// The other app's version, while the user decides which one to keep.
    private(set) var conflict: NoteFileSnapshot?

    @ObservationIgnored private(set) var key: NoteDocumentKey
    @ObservationIgnored var bookmarkRenewed: ((_ old: Data, _ new: Data) -> Void)?

    private var storedText = ""
    private var hasLoaded = false
    @ObservationIgnored private var savedText = ""
    @ObservationIgnored private var panes: [PaneState] = []
    @ObservationIgnored private var session: NoteFileSession?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var delayedSave: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    private static let saveDelay: Duration = .milliseconds(400)

    init(key: NoteDocumentKey) {
        self.key = key
        session = key.reference.map(NoteFileSession.init(reference:))
    }

    var isLinked: Bool {
        if case .internalNote = key { false } else { true }
    }

    var hasUnsavedText: Bool { storedText != savedText }
    var isEditable: Bool { hasLoaded && !isLoading && accessError == nil }

    // MARK: Panes

    func attach(_ pane: PaneState) {
        guard !panes.contains(where: { $0.id == pane.id }) else { return }
        panes.append(pane)
        if !hasLoaded { showCachedText() }
    }

    func detach(paneID: UUID) {
        panes.removeAll { $0.id == paneID }
    }

    var isInUse: Bool { !panes.isEmpty }

    /// Shows the pane's stored note again after something other than typing changed it.
    func reloadInternalNote() {
        guard case .internalNote = key, let pane = panes.first else { return }
        delayedSave?.cancel()
        delayedSave = nil
        savedText = pane.noteText
        storedText = pane.noteText
    }

    /// Text known without touching the file, so a pane is never blank while its file opens.
    private func showCachedText() {
        guard let pane = panes.first else { return }
        savedText = pane.noteText
        storedText = pane.noteDraftText ?? pane.noteText
        if case .internalNote = key { hasLoaded = true }
        if case .missingFile = key {
            hasLoaded = true
            accessError = pane.noteStorageKind == .obsidianVault
                ? "Reconnect the Obsidian vault to edit this note."
                : NoteFileError.missingBookmark.localizedDescription
        }
    }

    // MARK: Loading

    /// Opens the file the first time, and later looks for changes made by other apps.
    func refresh() async {
        if let loadTask { return await loadTask.value }
        guard session != nil else { return }
        let task = Task { hasLoaded ? await checkForExternalChange() : await load() }
        loadTask = task
        await task.value
        loadTask = nil
    }

    private func load() async {
        guard let session else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let snapshot = try await session.open()
            hasLoaded = true
            accessError = nil
            let draftPane = panes.first { $0.noteDraftText != nil }
            let draft = draftPane?.noteDraftText
            let fileIsUnchanged = draftPane?.noteLastKnownContentHash == snapshot.contentHash

            if let draft, draft != snapshot.text {
                // Typing that never reached the file. Finish saving it, or ask if the file moved on.
                storedText = draft
                savedText = snapshot.text
                if fileIsUnchanged {
                    apply(snapshot, keepingDraft: true)
                    scheduleSave()
                } else {
                    startConflict(with: snapshot)
                }
            } else {
                adopt(snapshot)
            }
        } catch {
            accessError = error.localizedDescription
            status = .failed(error.localizedDescription)
        }
    }

    private func checkForExternalChange() async {
        guard let session, conflict == nil else { return }
        await saveTask?.value
        do {
            let change = try await session.externalChange()
            accessError = nil
            guard let change else {
                if case .failed = status {
                    status = .saved
                    if hasUnsavedText { scheduleSave() }
                }
                return
            }
            if hasUnsavedText {
                startConflict(with: change)
            } else {
                await session.accept(change)
                adopt(change)
            }
        } catch {
            accessError = error.localizedDescription
            status = .failed(error.localizedDescription)
        }
    }

    /// Shows a version of the file as the current, saved text.
    private func adopt(_ snapshot: NoteFileSnapshot) {
        storedText = snapshot.text
        savedText = snapshot.text
        conflict = nil
        status = .saved
        apply(snapshot, keepingDraft: false)
    }

    private func apply(_ snapshot: NoteFileSnapshot, keepingDraft: Bool) {
        for pane in panes {
            pane.applyNoteSnapshot(snapshot)
            if !keepingDraft { pane.noteDraftText = nil }
        }
        if let renewed = snapshot.renewedBookmarkData { renewBookmark(to: renewed) }
    }

    private func startConflict(with snapshot: NoteFileSnapshot) {
        delayedSave?.cancel()
        conflict = snapshot
        status = .conflict
        keepDraft()
    }

    private func renewBookmark(to renewed: Data) {
        switch key.reference {
        case .bookmarkedFile(let old), .obsidianVault(let old, _):
            bookmarkRenewed?(old, renewed)
        case .directURL, nil:
            break
        }
    }

    /// Switches this editor and its panes to a renewed file permission.
    func replaceBookmark(_ old: Data, with new: Data) {
        switch key.reference {
        case .bookmarkedFile(old):
            key = .file(.bookmarkedFile(new))
            panes.forEach { $0.noteFileBookmarkData = new }
        case .obsidianVault(old, let relativePath):
            key = .file(.obsidianVault(folderBookmarkData: new, relativePath: relativePath))
            for pane in panes where pane.noteVaultBookmarkData != nil { pane.noteVaultBookmarkData = new }
        case .bookmarkedFile, .obsidianVault, .directURL, nil:
            return
        }
        if let session, let reference = key.reference { Task { await session.use(reference) } }
    }

    // MARK: Saving

    private func scheduleSave() {
        guard isEditable, conflict == nil else { return }
        delayedSave?.cancel()
        delayedSave = Task { [weak self] in
            try? await Task.sleep(for: Self.saveDelay)
            guard !Task.isCancelled else { return }
            self?.startSave()
        }
    }

    private func startSave() {
        delayedSave = nil
        guard hasUnsavedText, isEditable, conflict == nil else { return }
        guard let session else {
            savedText = storedText
            panes.forEach { $0.noteText = storedText }
            return
        }
        guard saveTask == nil else { return }

        keepDraft()
        status = .saving
        let textToSave = storedText
        saveTask = Task {
            do {
                switch try await session.save(textToSave) {
                case .saved(let snapshot):
                    savedText = textToSave
                    status = .saved
                    apply(snapshot, keepingDraft: hasUnsavedText)
                case .conflict(let onDisk):
                    startConflict(with: onDisk)
                }
            } catch {
                status = .failed(error.localizedDescription)
            }
            saveTask = nil
            // Typing went on while the file was being written.
            if status == .saved, hasUnsavedText { scheduleSave() }
        }
    }

    private func keepDraft() {
        guard isLinked, hasUnsavedText else { return }
        for pane in panes where pane.noteDraftText != storedText {
            pane.noteDraftText = storedText
        }
    }

    /// Puts unsaved text somewhere safe right away, without waiting for the file.
    func keepUnsavedText() {
        if session == nil { startSave() } else { keepDraft() }
    }

    /// Keeps unsaved text, then finishes saving it.
    func flush() async {
        keepUnsavedText()
        if delayedSave != nil {
            delayedSave?.cancel()
            delayedSave = nil
        }
        startSave()
        while let saveTask {
            await saveTask.value
            startSaveIfTypingContinued()
        }
    }

    private func startSaveIfTypingContinued() {
        guard status == .saving || status == .saved, hasUnsavedText else { return }
        delayedSave?.cancel()
        startSave()
    }

    func retrySaving() {
        guard case .failed = status else { return }
        startSave()
    }

    // MARK: Conflicts

    func reloadFromFile() async {
        guard let session, let conflict else { return }
        await session.accept(conflict)
        adopt(conflict)
    }

    func overwriteFile() async {
        guard let session else { return }
        let textToSave = storedText
        status = .saving
        do {
            let snapshot = try await session.overwrite(textToSave)
            conflict = nil
            savedText = textToSave
            status = .saved
            apply(snapshot, keepingDraft: hasUnsavedText)
            if hasUnsavedText { scheduleSave() }
        } catch {
            status = conflict == nil ? .failed(error.localizedDescription) : .conflict
            keepDraft()
        }
    }

    // MARK: Added text

    /// Adds a block after the existing text, separated by a blank line.
    /// - Returns: exactly what was inserted, for `remove(_:)`, or nil if the note can't be edited.
    func append(_ block: String) async -> String? {
        await refresh()
        guard isEditable, conflict == nil else { return nil }
        let separator = if storedText.isEmpty || storedText.hasSuffix("\n\n") {
            ""
        } else if storedText.hasSuffix("\n") {
            "\n"
        } else {
            "\n\n"
        }
        let inserted = separator + block + "\n"
        text = storedText + inserted
        await flush()
        return inserted
    }

    /// Takes back text added by `append(_:)`. Does nothing if it was edited since.
    func remove(_ inserted: String) async -> Bool {
        await refresh()
        guard isEditable, conflict == nil,
              let range = storedText.range(of: inserted, options: [.backwards, .literal]) else {
            return false
        }
        var remaining = storedText
        remaining.removeSubrange(range)
        text = remaining
        await flush()
        return true
    }
}
