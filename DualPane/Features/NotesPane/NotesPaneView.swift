import Combine
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct NotesPaneView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var vaultStore: NoteVaultStore
    @Bindable var pane: PaneState

    @State private var draft = ""
    @State private var pendingSave: Task<Void, Never>?
    @State private var fileSession = NoteFileSession()
    @State private var saveState: NoteSaveState = .idle
    @State private var isLoadingExternalNote = false
    @State private var externalAccessError: String?
    @State private var operationErrorMessage: String?
    @State private var conflictingSnapshot: NoteFileSnapshot?
    @State private var showsConflictResolution = false
    @State private var showsClearConfirmation = false
    @State private var showsNoteImporter = false
    @State private var showsVaultImporter = false
    @State private var showsVaultBrowser = false
    @State private var exportDocument: MarkdownNoteDocument?
    @State private var exportPurpose: NoteExportPurpose = .manualCopy
    @State private var showsExporter = false

    var body: some View {
        VStack(spacing: 0) {
            notesToolbar

            if let externalAccessError, pane.noteStorageKind != .internalNote {
                externalErrorBanner(externalAccessError)
            }

            TextEditor(text: $draft)
                .padding(.horizontal, 4)
                .scrollContentBackground(.hidden)
                .background(Color(uiColor: .systemBackground))
                .disabled(isLoadingExternalNote || externalAccessError != nil)
                .overlay {
                    if isLoadingExternalNote {
                        ProgressView("Opening note…")
                            .padding()
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .accessibilityLabel("Notes editor")
        }
        .task(id: noteSourceIdentity) {
            await loadCurrentSource()
        }
        .onChange(of: draft) { _, _ in scheduleSave() }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task { await refreshFromDiskIfNeeded() }
            } else {
                flush()
            }
        }
        .onDisappear { flush() }
        .fileImporter(
            isPresented: $showsNoteImporter,
            allowedContentTypes: [.markdownNote, .plainText]
        ) { result in
            handleNoteImport(result)
        }
        .fileImporter(
            isPresented: $showsVaultImporter,
            allowedContentTypes: [.folder]
        ) { result in
            handleVaultSelection(result)
        }
        .fileExporter(
            isPresented: $showsExporter,
            document: exportDocument,
            contentType: .markdownNote,
            defaultFilename: noteExportBaseName
        ) { result in
            handleExportCompletion(result)
        }
        .sheet(isPresented: $showsVaultBrowser) {
            ObsidianVaultBrowserView(vaultStore: vaultStore, openNote: openVaultNote)
        }
        .confirmationDialog(
            "The File Changed Outside DualPane",
            isPresented: $showsConflictResolution,
            titleVisibility: .visible
        ) {
            Button("Reload External File") { reloadAfterConflict() }
            Button("Keep My Version", role: .destructive) { overwriteAfterConflict() }
            Button("Save My Version as a Copy") { exportConflictCopy() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Choose which version to keep. DualPane will not overwrite an external change automatically.")
        }
        .confirmationDialog(
            "Clear this note?",
            isPresented: $showsClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear Note", role: .destructive) { clearNote() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(pane.noteStorageKind == .internalNote
                 ? "This clears the saved note in DualPane."
                 : "This clears the linked Markdown file and can affect other apps using it.")
        }
        .alert("Note Error", isPresented: operationErrorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(operationErrorMessage ?? "The note operation could not be completed.")
        }
    }

    private var notesToolbar: some View {
        HStack(spacing: 6) {
            Label(sourceDisplayName, systemImage: pane.noteStorageKind.systemImage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer(minLength: 4)

            saveStatus

            Button(role: .destructive) {
                showsClearConfirmation = true
            } label: {
                Image(systemName: "trash")
                    .frame(minWidth: 28, minHeight: 28)
            }
            .disabled(draft.isEmpty)
            .accessibilityLabel("Clear notes")

            Menu {
                Section("Files") {
                    Button {
                        showsNoteImporter = true
                    } label: {
                        Label("Open Markdown or Text…", systemImage: "doc.badge.plus")
                    }

                    Button {
                        beginExport(purpose: .manualCopy)
                    } label: {
                        Label("Save a Markdown Copy…", systemImage: "square.and.arrow.down")
                    }

                    ShareLink(item: draft, subject: Text(noteExportBaseName)) {
                        Label("Share to Apple Notes…", systemImage: "square.and.arrow.up")
                    }
                    .disabled(draft.isEmpty)
                }

                Section("Obsidian") {
                    if vaultStore.isConnected {
                        Button {
                            showsVaultBrowser = true
                        } label: {
                            Label("Open from \(vaultStore.vaultName ?? "Vault")…", systemImage: "books.vertical")
                        }

                        if pane.noteStorageKind == .obsidianVault {
                            Button(action: openCurrentNoteInObsidian) {
                                Label("Open in Obsidian", systemImage: "arrow.up.forward.app")
                            }
                        }

                        Button {
                            showsVaultImporter = true
                        } label: {
                            Label("Change Vault…", systemImage: "folder.badge.gearshape")
                        }

                        Button(role: .destructive) {
                            vaultStore.disconnect()
                        } label: {
                            Label("Disconnect Vault", systemImage: "xmark.circle")
                        }
                    } else {
                        Button {
                            showsVaultImporter = true
                        } label: {
                            Label("Connect Obsidian Vault…", systemImage: "folder.badge.plus")
                        }
                    }
                }

                if pane.noteStorageKind != .internalNote {
                    Section {
                        Button(action: makeInternalCopy) {
                            Label("Make Internal Copy", systemImage: "doc.on.doc")
                        }
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(minWidth: 28, minHeight: 28)
            }
            .accessibilityLabel("Note actions")
            .accessibilityIdentifier("Note actions")
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 3)
        .background(Color(uiColor: .tertiarySystemBackground))
    }

    @ViewBuilder
    private var saveStatus: some View {
        switch saveState {
        case .idle:
            EmptyView()
        case .saving:
            ProgressView()
                .controlSize(.mini)
                .accessibilityLabel("Saving note")
        case .saved:
            if pane.noteStorageKind != .internalNote {
                Image(systemName: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Note saved")
            }
        case .conflict:
            Button {
                showsConflictResolution = true
            } label: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .frame(minWidth: 28, minHeight: 28)
            }
            .accessibilityLabel("Resolve note conflict")
        case .error:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .accessibilityLabel("Note save error")
        }
    }

    private func externalErrorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.caption2)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button("Use Internal Copy", action: makeInternalCopy)
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.12))
    }

    private var operationErrorBinding: Binding<Bool> {
        Binding(
            get: { operationErrorMessage != nil },
            set: { if !$0 { operationErrorMessage = nil } }
        )
    }

    private var sourceDisplayName: String {
        switch pane.noteStorageKind {
        case .internalNote:
            "Internal note"
        case .linkedFile:
            pane.noteFileDisplayName ?? "Linked file"
        case .obsidianVault:
            pane.noteFileRelativePath ?? "Obsidian vault"
        }
    }

    private var externalReference: NoteFileReference? {
        switch pane.noteStorageKind {
        case .internalNote:
            return nil
        case .linkedFile:
            return pane.noteFileBookmarkData.map(NoteFileReference.bookmarkedFile)
        case .obsidianVault:
            guard let folderBookmarkData = vaultStore.folderBookmarkData,
                  let relativePath = pane.noteFileRelativePath else {
                return nil
            }
            return .obsidianVault(
                folderBookmarkData: folderBookmarkData,
                relativePath: relativePath
            )
        }
    }

    private var noteSourceIdentity: String {
        switch pane.noteStorageKind {
        case .internalNote:
            return "internal:\(pane.id)"
        case .linkedFile:
            let hash = pane.noteFileBookmarkData.map(NoteFileService.contentHash(for:)) ?? "missing"
            return "file:\(hash)"
        case .obsidianVault:
            let vaultHash = vaultStore.folderBookmarkData.map(NoteFileService.contentHash(for:)) ?? "missing"
            return "vault:\(vaultHash):\(pane.noteFileRelativePath ?? "missing")"
        }
    }

    private var noteExportBaseName: String {
        let original = pane.noteFileDisplayName
            ?? pane.noteFileRelativePath.map { URL(fileURLWithPath: $0).lastPathComponent }
            ?? "DualPane Note"
        let withoutExtension = URL(fileURLWithPath: original).deletingPathExtension().lastPathComponent
        return withoutExtension.isEmpty ? "DualPane Note" : withoutExtension
    }

    @MainActor
    private func loadCurrentSource() async {
        pendingSave?.cancel()
        conflictingSnapshot = nil
        showsConflictResolution = false
        externalAccessError = nil
        saveState = .idle

        guard pane.noteStorageKind != .internalNote else {
            draft = pane.noteText
            return
        }

        guard let reference = externalReference else {
            draft = pane.noteText
            externalAccessError = pane.noteStorageKind == .obsidianVault
                ? "Reconnect the Obsidian vault to edit this cached note."
                : NoteFileError.missingBookmark.localizedDescription
            saveState = .error
            return
        }

        isLoadingExternalNote = true
        defer { isLoadingExternalNote = false }
        do {
            let snapshot = try await fileSession.open(reference)
            pane.applyNoteSnapshot(snapshot)
            draft = snapshot.text
            saveState = .saved
        } catch {
            draft = pane.noteText
            externalAccessError = error.localizedDescription
            saveState = .error
        }
    }

    private func scheduleSave() {
        guard draft != pane.noteText,
              conflictingSnapshot == nil,
              externalAccessError == nil else {
            return
        }

        pendingSave?.cancel()
        let textToSave = draft
        pendingSave = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: 400_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await save(textToSave)
        }
    }

    @MainActor
    private func save(_ text: String) async {
        guard pane.noteStorageKind != .internalNote else {
            pane.noteText = text
            saveState = .idle
            return
        }
        guard let reference = externalReference else { return }

        saveState = .saving
        do {
            switch try await fileSession.save(text, to: reference) {
            case .saved(let snapshot):
                pane.applyNoteSnapshot(snapshot)
                saveState = draft == text ? .saved : .saving
            case .conflict(let diskSnapshot):
                conflictingSnapshot = diskSnapshot
                saveState = .conflict
                showsConflictResolution = true
            }
        } catch {
            saveState = .error
            operationErrorMessage = error.localizedDescription
        }
    }

    private func flush() {
        pendingSave?.cancel()
        guard draft != pane.noteText, conflictingSnapshot == nil else { return }
        if pane.noteStorageKind == .internalNote {
            pane.noteText = draft
        } else {
            let textToSave = draft
            Task { @MainActor in await save(textToSave) }
        }
    }

    @MainActor
    private func refreshFromDiskIfNeeded() async {
        guard pane.noteStorageKind != .internalNote,
              externalAccessError == nil,
              conflictingSnapshot == nil,
              let reference = externalReference else {
            return
        }

        do {
            guard let snapshot = try await fileSession.externalChange(for: reference) else { return }
            if draft == pane.noteText {
                await fileSession.accept(snapshot, for: reference)
                pane.applyNoteSnapshot(snapshot)
                draft = snapshot.text
                saveState = .saved
            } else {
                conflictingSnapshot = snapshot
                saveState = .conflict
                showsConflictResolution = true
            }
        } catch {
            externalAccessError = error.localizedDescription
            saveState = .error
        }
    }

    private func handleNoteImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            Task { @MainActor in
                isLoadingExternalNote = true
                defer { isLoadingExternalNote = false }
                do {
                    let bookmarkData = try NoteFileService.bookmark(for: url)
                    let reference = NoteFileReference.bookmarkedFile(bookmarkData)
                    let snapshot = try await fileSession.open(reference)
                    pane.attachLinkedNote(bookmarkData: bookmarkData, snapshot: snapshot)
                    draft = snapshot.text
                    externalAccessError = nil
                    saveState = .saved
                } catch {
                    operationErrorMessage = error.localizedDescription
                }
            }
        case .failure(let error):
            operationErrorMessage = error.localizedDescription
        }
    }

    private func handleVaultSelection(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            do {
                try vaultStore.connect(to: url)
                Task { @MainActor in
                    await Task.yield()
                    showsVaultBrowser = true
                }
            } catch {
                operationErrorMessage = error.localizedDescription
            }
        case .failure(let error):
            operationErrorMessage = error.localizedDescription
        }
    }

    private func openVaultNote(_ note: VaultNote) {
        guard let folderBookmarkData = vaultStore.folderBookmarkData else { return }
        let reference = NoteFileReference.obsidianVault(
            folderBookmarkData: folderBookmarkData,
            relativePath: note.relativePath
        )
        Task { @MainActor in
            isLoadingExternalNote = true
            defer { isLoadingExternalNote = false }
            do {
                let snapshot = try await fileSession.open(reference)
                pane.attachVaultNote(relativePath: note.relativePath, snapshot: snapshot)
                draft = snapshot.text
                externalAccessError = nil
                saveState = .saved
            } catch {
                operationErrorMessage = error.localizedDescription
            }
        }
    }

    private func openCurrentNoteInObsidian() {
        guard let vaultName = vaultStore.vaultName,
              let relativePath = pane.noteFileRelativePath,
              let url = ObsidianLinkBuilder.openNoteURL(
                vaultName: vaultName,
                relativePath: relativePath
              ) else {
            operationErrorMessage = "The Obsidian link could not be created."
            return
        }
        openURL(url)
    }

    private func makeInternalCopy() {
        pendingSave?.cancel()
        pane.noteText = draft
        pane.detachNoteAsInternalCopy()
        externalAccessError = nil
        conflictingSnapshot = nil
        saveState = .idle
    }

    private func clearNote() {
        if pane.noteStorageKind == .internalNote {
            draft = ""
            pane.noteText = ""
        } else {
            draft = ""
        }
    }

    private func reloadAfterConflict() {
        showsConflictResolution = false
        Task { await loadCurrentSource() }
    }

    private func overwriteAfterConflict() {
        showsConflictResolution = false
        guard let reference = externalReference else { return }
        let textToSave = draft
        Task { @MainActor in
            saveState = .saving
            do {
                let snapshot = try await fileSession.overwrite(textToSave, at: reference)
                pane.applyNoteSnapshot(snapshot)
                conflictingSnapshot = nil
                saveState = .saved
            } catch {
                saveState = .error
                operationErrorMessage = error.localizedDescription
            }
        }
    }

    private func exportConflictCopy() {
        showsConflictResolution = false
        beginExport(purpose: .conflictCopy)
    }

    private func beginExport(purpose: NoteExportPurpose) {
        exportPurpose = purpose
        exportDocument = MarkdownNoteDocument(text: draft)
        showsExporter = true
    }

    private func handleExportCompletion(_ result: Result<URL, Error>) {
        switch result {
        case .success:
            if exportPurpose == .conflictCopy {
                Task { await loadCurrentSource() }
            }
        case .failure(let error):
            operationErrorMessage = error.localizedDescription
        }
        exportDocument = nil
    }
}

private enum NoteSaveState {
    case idle
    case saving
    case saved
    case conflict
    case error
}

private enum NoteExportPurpose {
    case manualCopy
    case conflictCopy
}
