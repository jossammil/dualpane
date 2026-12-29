import Foundation
import SwiftData

@Model
final class PaneState {
    @Attribute(.unique) var id: UUID
    var contentTypeRawValue: String
    var displayTitle: String?
    var webURLString: String?
    var noteText: String
    var noteStorageKindRawValue: String = NoteStorageKind.internalNote.rawValue
    var noteFileBookmarkData: Data?
    var noteFileRelativePath: String?
    var noteFileDisplayName: String?
    var noteLastKnownContentHash: String?
    var noteLastKnownModificationDate: Date?
    var pdfBookmarkData: Data?
    var pdfLastKnownFilename: String?
    var pdfLastPageIndex: Int?

    // Added in 1.1. New fields must be optional or have a default, so saved data keeps opening.

    /// Edits that haven't reached the linked file yet.
    var noteDraftText: String?
    /// The DualPane note this pane held before a file was linked.
    var noteInternalText: String?
    /// The vault this note belongs to, so connecting another vault doesn't redirect it.
    var noteVaultBookmarkData: Data?
    var noteVaultName: String?
    var noteShowsPreview: Bool = false
    /// A PDF kept by DualPane, relative to its Downloads folder.
    var pdfStoredFileName: String?
    var webPrefersDesktopSite: Bool = false

    init(
        id: UUID = UUID(),
        contentType: PaneContentType = .empty,
        displayTitle: String? = nil,
        webURLString: String? = nil,
        noteText: String = "",
        noteStorageKind: NoteStorageKind = .internalNote,
        noteFileBookmarkData: Data? = nil,
        noteFileRelativePath: String? = nil,
        noteFileDisplayName: String? = nil,
        noteLastKnownContentHash: String? = nil,
        noteLastKnownModificationDate: Date? = nil,
        pdfBookmarkData: Data? = nil,
        pdfLastKnownFilename: String? = nil,
        pdfLastPageIndex: Int? = nil
    ) {
        self.id = id
        self.contentTypeRawValue = contentType.rawValue
        self.displayTitle = displayTitle
        self.webURLString = webURLString
        self.noteText = noteText
        self.noteStorageKindRawValue = noteStorageKind.rawValue
        self.noteFileBookmarkData = noteFileBookmarkData
        self.noteFileRelativePath = noteFileRelativePath
        self.noteFileDisplayName = noteFileDisplayName
        self.noteLastKnownContentHash = noteLastKnownContentHash
        self.noteLastKnownModificationDate = noteLastKnownModificationDate
        self.pdfBookmarkData = pdfBookmarkData
        self.pdfLastKnownFilename = pdfLastKnownFilename
        self.pdfLastPageIndex = pdfLastPageIndex
    }

    var contentType: PaneContentType {
        get { PaneContentType(rawValue: contentTypeRawValue) ?? .empty }
        set { contentTypeRawValue = newValue.rawValue }
    }

    var noteStorageKind: NoteStorageKind {
        get { NoteStorageKind(rawValue: noteStorageKindRawValue) ?? .internalNote }
        set { noteStorageKindRawValue = newValue.rawValue }
    }

    var headerTitle: String {
        switch contentType {
        case .empty:
            "Empty pane"
        case .pdf:
            pdfLastKnownFilename ?? "PDF"
        case .web:
            displayTitle ?? webURLString.flatMap(Self.hostName(from:)) ?? "Website"
        case .notes:
            noteFileDisplayName ?? "Notes"
        }
    }

    func attachLinkedNote(bookmarkData: Data, snapshot: NoteFileSnapshot) {
        keepInternalNote()
        contentType = .notes
        noteStorageKind = .linkedFile
        noteFileBookmarkData = bookmarkData
        noteFileRelativePath = nil
        noteVaultBookmarkData = nil
        noteVaultName = nil
        noteDraftText = nil
        applyNoteSnapshot(snapshot)
    }

    func attachVaultNote(
        relativePath: String,
        vaultBookmarkData: Data?,
        vaultName: String?,
        snapshot: NoteFileSnapshot
    ) {
        keepInternalNote()
        contentType = .notes
        noteStorageKind = .obsidianVault
        noteFileBookmarkData = nil
        noteFileRelativePath = relativePath
        noteVaultBookmarkData = vaultBookmarkData
        noteVaultName = vaultName
        noteDraftText = nil
        applyNoteSnapshot(snapshot)
    }

    /// Stops using the linked file and keeps `text` as a note stored in DualPane.
    func detachNoteAsInternalCopy(text: String) {
        noteStorageKind = .internalNote
        noteText = text
        noteDraftText = nil
        noteFileBookmarkData = nil
        noteFileRelativePath = nil
        noteFileDisplayName = nil
        noteVaultBookmarkData = nil
        noteVaultName = nil
        noteLastKnownContentHash = nil
        noteLastKnownModificationDate = nil
    }

    /// Goes back to the DualPane note that a linked file or another note replaced.
    func restoreInternalNote() {
        guard let earlierText = noteInternalText else { return }
        let replacedText = noteStorageKind == .internalNote && !noteText.isEmpty ? noteText : nil
        detachNoteAsInternalCopy(text: earlierText)
        noteInternalText = replacedText
    }

    private func keepInternalNote() {
        guard noteStorageKind == .internalNote, !noteText.isEmpty, noteText != noteInternalText else { return }
        noteInternalText = [noteInternalText, noteText].compactMap { $0 }.joined(separator: "\n\n---\n\n")
    }

    func applyNoteSnapshot(_ snapshot: NoteFileSnapshot) {
        noteText = snapshot.text
        noteFileDisplayName = snapshot.displayName
        noteLastKnownContentHash = snapshot.contentHash
        noteLastKnownModificationDate = snapshot.modificationDate
    }

    func showPDF(bookmarkData: Data?, storedFileName: String?, name: String) {
        // Choosing the same file again, for example after a restore, keeps the page.
        if pdfLastKnownFilename != name { pdfLastPageIndex = nil }
        contentType = .pdf
        pdfBookmarkData = bookmarkData
        pdfStoredFileName = storedFileName
        pdfLastKnownFilename = name
    }

    func closePDF() {
        pdfBookmarkData = nil
        pdfStoredFileName = nil
        pdfLastKnownFilename = nil
        pdfLastPageIndex = nil
        contentType = .empty
    }

    func duplicate() -> PaneState {
        let copy = PaneState(
            contentType: contentType,
            displayTitle: displayTitle,
            webURLString: webURLString,
            noteText: noteText,
            noteStorageKind: noteStorageKind,
            noteFileBookmarkData: noteFileBookmarkData,
            noteFileRelativePath: noteFileRelativePath,
            noteFileDisplayName: noteFileDisplayName,
            noteLastKnownContentHash: noteLastKnownContentHash,
            noteLastKnownModificationDate: noteLastKnownModificationDate,
            pdfBookmarkData: pdfBookmarkData,
            pdfLastKnownFilename: pdfLastKnownFilename,
            pdfLastPageIndex: pdfLastPageIndex
        )
        copy.noteDraftText = noteDraftText
        copy.noteInternalText = noteInternalText
        copy.noteVaultBookmarkData = noteVaultBookmarkData
        copy.noteVaultName = noteVaultName
        copy.noteShowsPreview = noteShowsPreview
        copy.pdfStoredFileName = pdfStoredFileName
        copy.webPrefersDesktopSite = webPrefersDesktopSite
        return copy
    }

    private static func hostName(from value: String) -> String? {
        guard let url = URL(string: value) else { return nil }
        return url.host(percentEncoded: false)
    }
}
