import Foundation
import Observation
import SwiftUI

/// The open workspace: which pane fills the screen, and everything that passes from one pane to
/// the other.
@MainActor
@Observable
final class WorkspaceSession {
    /// A short message at the bottom of the workspace, with an optional button.
    struct Notice: Identifiable {
        struct Action {
            let title: String
            let perform: @MainActor () -> Void
        }

        let id = UUID()
        let text: String
        var action: Action?
    }

    struct PendingCapture: Identifiable {
        let id = UUID()
        var capture: Capture
        let paneID: UUID
    }

    let workspace: Workspace
    @ObservationIgnored let runtimes: PaneRuntimeStore

    var maximizedPaneID: UUID?
    var notice: Notice?
    /// Waiting for the user to write a comment.
    var captureNeedingComment: PendingCapture?
    /// Waiting for the user to say which note to use.
    var captureNeedingNote: PendingCapture?

    init(workspace: Workspace, runtimes: PaneRuntimeStore) {
        self.workspace = workspace
        self.runtimes = runtimes
    }

    func label(for pane: PaneState) -> String {
        pane.id == workspace.paneA.id ? "Pane A" : "Pane B"
    }

    func otherPane(than paneID: UUID) -> PaneState {
        workspace.paneA.id == paneID ? workspace.paneB : workspace.paneA
    }

    func toggleMaximize(_ pane: PaneState) {
        maximizedPaneID = maximizedPaneID == pane.id ? nil : pane.id
    }

    func swapPanes() {
        let originalPaneA = workspace.paneA
        workspace.paneA = workspace.paneB
        workspace.paneB = originalPaneA
        workspace.updatedAt = .now
    }

    func show(_ text: String, action: Notice.Action? = nil) {
        notice = Notice(text: text, action: action)
        AccessibilityNotification.Announcement(text).post()
    }

    // MARK: Opening things

    func openWebPage(_ url: URL, in pane: PaneState) {
        reveal(pane)
        pane.contentType = .web
        pane.webURLString = url.absoluteString
        pane.displayTitle = nil
        runtimes.webController(for: pane.id).load(url)
    }

    func openInOtherPane(_ url: URL, from paneID: UUID) {
        openWebPage(url, in: otherPane(than: paneID))
    }

    /// Opens a note's web link next to the note, unless the other pane is showing something else.
    func openLinkFromNote(_ url: URL, in pane: PaneState) -> Bool {
        let otherPane = otherPane(than: pane.id)
        guard WebNavigationPolicy.isWebAddress(url), [.web, .empty].contains(otherPane.contentType) else { return false }
        openWebPage(url, in: otherPane)
        return true
    }

    func openStoredPDF(_ fileName: String, in pane: PaneState) {
        reveal(pane)
        pane.showPDF(bookmarkData: nil, storedFileName: fileName, name: fileName)
    }

    func downloadFinished(_ fileName: String, from paneID: UUID) {
        guard fileName.lowercased().hasSuffix(".pdf") else {
            show("Saved “\(fileName)” in Downloads. Find it in Settings.")
            return
        }
        let otherPane = otherPane(than: paneID)
        show("Saved “\(fileName)”.", action: .init(title: "Open in \(label(for: otherPane))") { [weak self] in
            self?.openStoredPDF(fileName, in: otherPane)
        })
    }

    private func reveal(_ pane: PaneState) {
        if let maximizedPaneID, maximizedPaneID != pane.id { self.maximizedPaneID = nil }
    }

    // MARK: Capturing text

    func capture(_ capture: Capture, from pane: PaneState, withComment: Bool) {
        let pending = PendingCapture(capture: capture, paneID: pane.id)
        if withComment {
            captureNeedingComment = pending
        } else {
            deliver(pending)
        }
    }

    /// Adds the capture to the note in the other pane, or asks which note to use.
    func deliver(_ pending: PendingCapture) {
        let otherPane = otherPane(than: pending.paneID)
        guard otherPane.contentType == .notes else {
            captureNeedingNote = pending
            return
        }
        Task { await add(pending.capture, to: runtimes.noteEditor(for: otherPane), named: otherPane.headerTitle) }
    }

    /// Shows the other pane's note and adds the capture to it. What the pane showed before is kept.
    func deliverToOtherPane(_ pending: PendingCapture) {
        let otherPane = otherPane(than: pending.paneID)
        reveal(otherPane)
        otherPane.contentType = .notes
        deliver(pending)
    }

    func deliver(_ pending: PendingCapture, toVaultNote note: VaultNote) {
        guard let editor = runtimes.noteEditor(forVaultNoteAt: note.relativePath) else { return }
        Task { await add(pending.capture, to: editor, named: note.displayName) }
    }

    func add(_ capture: Capture, to editor: NoteEditorModel, named noteName: String) async {
        guard let inserted = await editor.append(capture.markdown) else {
            show(editor.conflict == nil
                 ? "“\(noteName)” can’t be edited right now, so nothing was added."
                 : "“\(noteName)” changed in another app. Choose which version to keep, then add the text again.")
            return
        }
        // A note that's open in a pane keeps the text and shows its own warning.
        if !editor.isInUse, editor.hasUnsavedText {
            show("“\(noteName)” could not be saved, so nothing was added.")
            return
        }
        show("Added to “\(noteName)”.", action: .init(title: "Undo") { [weak self] in
            Task {
                let isRemoved = await editor.remove(inserted)
                self?.show(isRemoved ? "Removed from “\(noteName)”." : "That text was edited since, so it was left in place.")
            }
        })
    }
}
