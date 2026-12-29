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
        contentType = .notes
        noteStorageKind = .linkedFile
        noteFileBookmarkData = bookmarkData
        noteFileRelativePath = nil
        applyNoteSnapshot(snapshot)
    }

    func attachVaultNote(relativePath: String, snapshot: NoteFileSnapshot) {
        contentType = .notes
        noteStorageKind = .obsidianVault
        noteFileBookmarkData = nil
        noteFileRelativePath = relativePath
        applyNoteSnapshot(snapshot)
    }

    func detachNoteAsInternalCopy() {
        noteStorageKind = .internalNote
        noteFileBookmarkData = nil
        noteFileRelativePath = nil
        noteFileDisplayName = nil
        noteLastKnownContentHash = nil
        noteLastKnownModificationDate = nil
    }

    func applyNoteSnapshot(_ snapshot: NoteFileSnapshot) {
        noteText = snapshot.text
        noteFileDisplayName = snapshot.displayName
        noteLastKnownContentHash = snapshot.contentHash
        noteLastKnownModificationDate = snapshot.modificationDate
    }

    func duplicate() -> PaneState {
        PaneState(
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
    }

    private static func hostName(from value: String) -> String? {
        guard let url = URL(string: value) else { return nil }
        return url.host(percentEncoded: false)
    }
}
