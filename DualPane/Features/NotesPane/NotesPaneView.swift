import SwiftUI
import UniformTypeIdentifiers

struct NotesPaneView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(WorkspaceSession.self) private var session
    @EnvironmentObject private var vaultStore: NoteVaultStore
    @Bindable var pane: PaneState
    @Bindable var editor: NoteEditorModel

    @State private var isOpeningFile = false
    @State private var errorMessage: String?
    @State private var showsConflictResolution = false
    @State private var showsClearConfirmation = false
    @State private var showsNoteImporter = false
    @State private var showsVaultImporter = false
    @State private var showsVaultBrowser = false
    @State private var showsFind = false
    @State private var exportDocument: MarkdownNoteDocument?
    @State private var showsExporter = false
    @State private var reloadsAfterExport = false

    var body: some View {
        VStack(spacing: 0) {
            notesToolbar
            problemBanner
            content
        }
        .task(id: ObjectIdentifier(editor)) { await editor.refresh() }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active { Task { await editor.refresh() } }
        }
        .onChange(of: editor.conflict != nil, initial: true) { _, hasConflict in
            showsConflictResolution = hasConflict
        }
        .fileImporter(
            isPresented: $showsNoteImporter,
            allowedContentTypes: [.markdownNote, .plainText],
            onCompletion: openFile
        )
        // Two importers on one view cancel each other out, so this one sits on its own.
        .background {
            Color.clear.fileImporter(
                isPresented: $showsVaultImporter,
                allowedContentTypes: [.folder],
                onCompletion: connectVault
            )
        }
        .fileExporter(
            isPresented: $showsExporter,
            document: exportDocument,
            contentType: .markdownNote,
            defaultFilename: baseName,
            onCompletion: finishExport
        )
        .sheet(isPresented: $showsVaultBrowser) {
            ObsidianVaultBrowserView(vaultStore: vaultStore) { openVaultNote(at: $0.relativePath) }
        }
        .confirmationDialog(
            "This note changed in another app",
            isPresented: $showsConflictResolution,
            titleVisibility: .visible
        ) {
            Button("Use the Other Version") { Task { await editor.reloadFromFile() } }
            Button("Keep My Version", role: .destructive) { Task { await editor.overwriteFile() } }
            Button("Save Mine as a Copy") { beginExport(reloadingAfterwards: true) }
            Button("Decide Later", role: .cancel) {}
        } message: {
            Text("You also have changes here that aren’t in the file yet. Choose which version to keep.")
        }
        .confirmationDialog(
            "Clear this note?",
            isPresented: $showsClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear Note", role: .destructive) { editor.text = "" }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(editor.isLinked
                 ? "This empties the file itself, also for other apps that use it."
                 : "This empties the note saved in DualPane.")
        }
        .alert("Note Error", isPresented: errorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if pane.noteShowsPreview {
            MarkdownPreviewView(text: editor.text, openLink: openLink)
        } else {
            TextEditor(text: $editor.text)
                .findNavigator(isPresented: $showsFind)
                .padding(.horizontal, 4)
                .scrollContentBackground(.hidden)
                .background(Color(uiColor: .systemBackground))
                .disabled(!editor.isEditable || isOpeningFile)
                .overlay {
                    if editor.isLoading || isOpeningFile {
                        ProgressView("Opening note…")
                            .padding()
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .accessibilityLabel("Notes editor")
        }
    }

    // MARK: Toolbar

    private var notesToolbar: some View {
        HStack(spacing: 6) {
            Label(sourceName, systemImage: pane.noteStorageKind.systemImage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer(minLength: 4)

            saveStatus

            Button {
                pane.noteShowsPreview.toggle()
            } label: {
                Image(systemName: pane.noteShowsPreview ? "pencil" : "eye")
                    .frame(minWidth: 32, minHeight: 32)
            }
            .accessibilityLabel(pane.noteShowsPreview ? "Edit note" : "Preview note")

            noteMenu
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 1)
        .background(Color(uiColor: .tertiarySystemBackground))
    }

    @ViewBuilder
    private var saveStatus: some View {
        switch editor.status {
        case .idle:
            EmptyView()
        case .saving:
            ProgressView()
                .controlSize(.mini)
                .accessibilityLabel("Saving note")
        case .saved:
            if editor.isLinked {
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
                    .frame(minWidth: 32, minHeight: 32)
            }
            .accessibilityLabel("Choose which version to keep")
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .accessibilityLabel("Note not saved")
        }
    }

    private var noteMenu: some View {
        Menu {
            Section {
                Button {
                    pane.noteShowsPreview = false
                    showsFind = true
                } label: {
                    Label("Find in Note", systemImage: "magnifyingglass")
                }
                .disabled(editor.text.isEmpty)
            }

            Section("Files") {
                Button {
                    showsNoteImporter = true
                } label: {
                    Label("Open Markdown or Text…", systemImage: "doc.badge.plus")
                }

                Button {
                    beginExport(reloadingAfterwards: false)
                } label: {
                    Label("Save a Markdown Copy…", systemImage: "square.and.arrow.down")
                }

                ShareLink(item: editor.text, subject: Text(baseName)) {
                    Label("Share to Apple Notes…", systemImage: "square.and.arrow.up")
                }
                .disabled(editor.text.isEmpty)
            }

            Section("Obsidian") {
                if vaultStore.isConnected {
                    Button {
                        showsVaultBrowser = true
                    } label: {
                        Label("Open from \(vaultStore.vaultName ?? "Vault")…", systemImage: "books.vertical")
                    }
                } else {
                    Button {
                        showsVaultImporter = true
                    } label: {
                        Label("Connect Obsidian Vault…", systemImage: "folder.badge.plus")
                    }
                }

                if pane.noteStorageKind == .obsidianVault {
                    Button(action: openInObsidian) {
                        Label("Open in Obsidian", systemImage: "arrow.up.forward.app")
                    }
                }
            }

            Section {
                if editor.isLinked {
                    Button {
                        session.runtimes.makeInternalCopy(in: pane)
                    } label: {
                        Label("Keep a Copy in DualPane", systemImage: "doc.on.doc")
                    }
                }
                if pane.noteInternalText != nil {
                    Button {
                        Task { await session.runtimes.showEarlierNote(in: pane) }
                    } label: {
                        Label("Show Earlier DualPane Note", systemImage: "note.text")
                    }
                }
                Button(role: .destructive) {
                    showsClearConfirmation = true
                } label: {
                    Label("Clear Note", systemImage: "trash")
                }
                .disabled(editor.text.isEmpty || !editor.isEditable || editor.conflict != nil)
            }
        } label: {
            Image(systemName: "ellipsis")
                .frame(minWidth: 32, minHeight: 32)
        }
        .accessibilityLabel("Note actions")
        .accessibilityIdentifier("Note actions")
    }

    // MARK: Problems

    @ViewBuilder
    private var problemBanner: some View {
        if let accessError = editor.accessError {
            banner(accessError) {
                if case .missingFile = editor.key {
                    if pane.noteStorageKind == .obsidianVault {
                        Button("Connect Vault…") { showsVaultImporter = true }
                    } else {
                        Button("Choose File…") { showsNoteImporter = true }
                    }
                } else {
                    Button("Try Again") { Task { await editor.refresh() } }
                }
                Button("Use a Copy") { session.runtimes.makeInternalCopy(in: pane) }
            }
        } else if case .failed(let message) = editor.status {
            banner("Your last changes aren’t in the file yet. \(message)") {
                Button("Try Again", action: editor.retrySaving)
            }
        }
    }

    private func banner(_ message: String, @ViewBuilder actions: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(message)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            HStack(spacing: 16) { actions() }
                .fontWeight(.semibold)
                .frame(minHeight: 28)
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .background(Color.orange.opacity(0.12))
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    // MARK: Names

    private var sourceName: String {
        switch pane.noteStorageKind {
        case .internalNote: "DualPane note"
        case .linkedFile: pane.noteFileDisplayName ?? "Linked file"
        case .obsidianVault: pane.noteFileRelativePath ?? "Obsidian vault"
        }
    }

    private var baseName: String {
        let name = pane.noteFileDisplayName ?? pane.noteFileRelativePath ?? "DualPane Note"
        let baseName = ((name as NSString).lastPathComponent as NSString).deletingPathExtension
        return baseName.isEmpty ? "DualPane Note" : baseName
    }

    // MARK: Opening notes

    private func openFile(_ result: Result<URL, Error>) {
        open {
            let file = try await PickedNoteFile.read(from: result.get())
            await session.runtimes.openNoteFile(file, in: pane)
        }
    }

    private func openVaultNote(at relativePath: String) {
        open { try await session.runtimes.openVaultNote(at: relativePath, in: pane) }
    }

    private func open(_ work: @escaping @MainActor () async throws -> Void) {
        Task {
            isOpeningFile = true
            defer { isOpeningFile = false }
            do {
                try await work()
            } catch {
                report(error)
            }
        }
    }

    private func connectVault(_ result: Result<URL, Error>) {
        do {
            try vaultStore.connect(to: result.get())
            // A pane that was only waiting for its vault shows its note again by itself.
            if pane.noteStorageKind != .obsidianVault { showsVaultBrowser = true }
        } catch {
            report(error)
        }
    }

    private func openInObsidian() {
        guard let vaultName = pane.noteVaultName ?? vaultStore.vaultName,
              let relativePath = pane.noteFileRelativePath,
              let url = ObsidianLinkBuilder.openNoteURL(vaultName: vaultName, relativePath: relativePath) else {
            errorMessage = "The Obsidian link could not be created."
            return
        }
        Task {
            await editor.flush()
            openURL(url)
        }
    }

    // MARK: Links in the preview

    private func openLink(_ url: URL) -> OpenURLAction.Result {
        if let noteName = MarkdownDocument.wikilinkTarget(of: url) {
            openLinkedNote(named: noteName)
            return .handled
        }
        return session.openLinkFromNote(url, in: pane) ? .handled : .systemAction
    }

    private func openLinkedNote(named name: String) {
        guard let vaultName = vaultStore.vaultName, vaultStore.isConnected else {
            session.show("Connect your Obsidian vault to open links between notes.")
            return
        }
        if let ownVault = pane.noteVaultName, ownVault != vaultName {
            session.show("This note is from “\(ownVault)”. Connect that vault to open its links.")
            return
        }
        open {
            var note = VaultNote.linked(as: name, in: vaultStore.notes ?? [])
            if note == nil { note = VaultNote.linked(as: name, in: try await vaultStore.refreshNotes()) }
            guard let note else {
                session.show("“\(vaultName)” has no note called “\(name)”.")
                return
            }
            try await session.runtimes.openVaultNote(at: note.relativePath, in: pane)
        }
    }

    // MARK: Copies

    private func beginExport(reloadingAfterwards: Bool) {
        reloadsAfterExport = reloadingAfterwards
        exportDocument = MarkdownNoteDocument(text: editor.text)
        showsExporter = true
    }

    private func finishExport(_ result: Result<URL, Error>) {
        exportDocument = nil
        switch result {
        case .success:
            if reloadsAfterExport { Task { await editor.reloadFromFile() } }
        case .failure(let error):
            report(error)
        }
        reloadsAfterExport = false
    }

    private func report(_ error: Error) {
        guard (error as? CocoaError)?.code != .userCancelled else { return }
        errorMessage = error.localizedDescription
    }
}
