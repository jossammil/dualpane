import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Every workspace and note as one readable JSON file.
///
/// iOS ties file permissions to one installed copy of an app, so they're left out. After a
/// restore, panes that used a PDF or linked file ask for it again.
struct WorkspaceBackup: Codable, Equatable {
    struct WorkspaceRecord: Codable, Equatable {
        var name: String
        var createdAt: Date
        var updatedAt: Date
        var lastOpenedAt: Date
        var splitFraction: Double
        var usesEdgeToEdge: Bool
        var paneA: PaneRecord
        var paneB: PaneRecord
    }

    struct PaneRecord: Codable, Equatable {
        var contentType: String
        var displayTitle: String?
        var webURL: String?
        var noteText: String
        var noteStorage: String
        var noteRelativePath: String?
        var noteFileName: String?
        /// Optional, because backups made before 1.1 don't have it.
        var noteVaultName: String?
        var noteInternalText: String?
        var pdfFileName: String?
        var pdfPageIndex: Int?
    }

    enum RestoreError: LocalizedError, Equatable {
        case notABackup
        case newerVersion

        var errorDescription: String? {
            switch self {
            case .notABackup: "This file isn't a DualPane backup."
            case .newerVersion: "This backup was made by a newer version of DualPane. Update DualPane, then try again."
            }
        }
    }

    static let currentVersion = 1

    var format = "dualpane-backup"
    var version = WorkspaceBackup.currentVersion
    var createdAt: Date
    var workspaces: [WorkspaceRecord]

    init(workspaces: [Workspace], createdAt: Date = .now) {
        self.createdAt = createdAt
        self.workspaces = workspaces.map(WorkspaceRecord.init)
    }

    init(data: Data) throws {
        struct Header: Decodable {
            var format: String
            var version: Int
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let header = try? decoder.decode(Header.self, from: data), header.format == "dualpane-backup" else {
            throw RestoreError.notABackup
        }
        guard header.version <= Self.currentVersion else { throw RestoreError.newerVersion }
        do {
            self = try decoder.decode(Self.self, from: data)
        } catch {
            throw RestoreError.notABackup
        }
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    /// New workspaces with the backup's content. Existing ones are never changed.
    func makeWorkspaces() -> [Workspace] {
        workspaces.map { $0.makeWorkspace() }
    }
}

extension WorkspaceBackup.WorkspaceRecord {
    init(_ workspace: Workspace) {
        self.init(
            name: workspace.name,
            createdAt: workspace.createdAt,
            updatedAt: workspace.updatedAt,
            lastOpenedAt: workspace.lastOpenedAt,
            splitFraction: workspace.splitFraction,
            usesEdgeToEdge: workspace.usesEdgeToEdge,
            paneA: .init(workspace.paneA),
            paneB: .init(workspace.paneB)
        )
    }

    func makeWorkspace() -> Workspace {
        Workspace(
            name: name,
            createdAt: createdAt,
            updatedAt: updatedAt,
            lastOpenedAt: lastOpenedAt,
            splitFraction: splitFraction,
            usesEdgeToEdge: usesEdgeToEdge,
            paneA: paneA.makePane(),
            paneB: paneB.makePane()
        )
    }
}

extension WorkspaceBackup.PaneRecord {
    init(_ pane: PaneState) {
        self.init(
            contentType: pane.contentTypeRawValue,
            displayTitle: pane.displayTitle,
            webURL: pane.webURLString,
            noteText: pane.noteDraftText ?? pane.noteText,
            noteStorage: pane.noteStorageKindRawValue,
            noteRelativePath: pane.noteFileRelativePath,
            noteFileName: pane.noteFileDisplayName,
            noteVaultName: pane.noteVaultName,
            noteInternalText: pane.noteInternalText,
            pdfFileName: pane.pdfLastKnownFilename,
            pdfPageIndex: pane.pdfLastPageIndex
        )
    }

    func makePane() -> PaneState {
        let pane = PaneState(
            contentType: PaneContentType(rawValue: contentType) ?? .empty,
            displayTitle: displayTitle,
            webURLString: webURL,
            noteText: noteText,
            noteStorageKind: NoteStorageKind(rawValue: noteStorage) ?? .internalNote,
            noteFileRelativePath: noteRelativePath,
            noteFileDisplayName: noteFileName,
            pdfLastKnownFilename: pdfFileName,
            pdfLastPageIndex: pdfPageIndex
        )
        pane.noteVaultName = noteVaultName
        pane.noteInternalText = noteInternalText
        return pane
    }
}

struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
