import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppSettings.self) private var settings
    @Environment(Updater.self) private var updater
    @Query(sort: \Workspace.lastOpenedAt, order: .reverse) private var workspaces: [Workspace]

    @State private var selectedWorkspaceID: UUID?
    @State private var showsWorkspaceList = false
    @State private var showsSettings = false
    @State private var pendingIncomingNote: PendingIncomingNote?
    @State private var incomingNoteErrorMessage: String?
    @StateObject private var paneRuntimes = PaneRuntimeStore()

    private var selectedWorkspace: Workspace? {
        if let selectedWorkspaceID,
           let match = workspaces.first(where: { $0.id == selectedWorkspaceID }) {
            return match
        }
        return workspaces.first
    }

    var body: some View {
        Group {
            if let workspace = selectedWorkspace {
                WorkspaceEditorView(
                    workspace: workspace,
                    paneRuntimes: paneRuntimes,
                    showWorkspaces: { showsWorkspaceList = true },
                    showSettings: { showsSettings = true }
                )
                .id(workspace.id)
            } else {
                ProgressView("Preparing workspace…")
                    .task { ensureWorkspaceExists() }
            }
        }
        .sheet(isPresented: $showsWorkspaceList) {
            WorkspaceListView(selectedWorkspaceID: $selectedWorkspaceID)
        }
        .sheet(isPresented: $showsSettings) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showsSettings = false }
                        }
                    }
            }
        }
        .confirmationDialog(
            pendingIncomingNote.map { "Open \($0.snapshot.displayName)?" } ?? "Open note?",
            isPresented: incomingNoteBinding,
            titleVisibility: .visible
        ) {
            Button("Link in Pane A") { attachIncomingNote(to: \.paneA) }
            Button("Link in Pane B") { attachIncomingNote(to: \.paneB) }
            Button("Cancel", role: .cancel) { pendingIncomingNote = nil }
        } message: {
            Text("DualPane will edit this Markdown or text file in place. Changes made by other apps are checked before saving.")
        }
        .alert("Could Not Open Note", isPresented: incomingNoteErrorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(incomingNoteErrorMessage ?? "The file could not be opened as a note.")
        }
        .task {
            ensureWorkspaceExists()
            if selectedWorkspaceID == nil {
                selectedWorkspaceID = workspaces.first?.id
            }
        }
        .onChange(of: workspaces.map(\.id)) { _, ids in
            if let selectedWorkspaceID, ids.contains(selectedWorkspaceID) {
                return
            }
            self.selectedWorkspaceID = ids.first
        }
        .onChange(of: scenePhase, initial: true) { _, newPhase in
            if newPhase == .active {
                if settings.checksForUpdates { updater.check(channel: settings.updateChannel) }
            } else {
                try? modelContext.save()
            }
        }
        .onOpenURL(perform: prepareIncomingNote)
    }

    private var incomingNoteBinding: Binding<Bool> {
        Binding(
            get: { pendingIncomingNote != nil },
            set: { if !$0 { pendingIncomingNote = nil } }
        )
    }

    private var incomingNoteErrorBinding: Binding<Bool> {
        Binding(
            get: { incomingNoteErrorMessage != nil },
            set: { if !$0 { incomingNoteErrorMessage = nil } }
        )
    }

    private func ensureWorkspaceExists() {
        guard workspaces.isEmpty else { return }
        let workspace = Workspace()
        modelContext.insert(workspace)
        try? modelContext.save()
        selectedWorkspaceID = workspace.id
    }

    private func prepareIncomingNote(_ url: URL) {
        guard url.isFileURL else {
            incomingNoteErrorMessage = "DualPane can open Markdown and plain-text files from Files or another app."
            return
        }

        Task { @MainActor in
            do {
                let incomingNote = try await Task.detached(priority: .userInitiated) {
                    let bookmarkData = try NoteFileService.bookmark(for: url)
                    let snapshot = try NoteFileService.snapshot(
                        for: .bookmarkedFile(bookmarkData)
                    )
                    return PendingIncomingNote(
                        bookmarkData: bookmarkData,
                        snapshot: snapshot
                    )
                }.value
                ensureWorkspaceExists()
                pendingIncomingNote = incomingNote
            } catch {
                incomingNoteErrorMessage = error.localizedDescription
            }
        }
    }

    private func attachIncomingNote(to panePath: KeyPath<Workspace, PaneState>) {
        guard let pendingIncomingNote,
              let workspace = selectedWorkspace ?? workspaces.first else {
            self.pendingIncomingNote = nil
            incomingNoteErrorMessage = "A workspace was not ready. Please open the file again."
            return
        }

        workspace[keyPath: panePath].attachLinkedNote(
            bookmarkData: pendingIncomingNote.bookmarkData,
            snapshot: pendingIncomingNote.snapshot
        )
        workspace.lastOpenedAt = .now
        try? modelContext.save()
        self.pendingIncomingNote = nil
    }
}

private struct PendingIncomingNote: Sendable {
    let bookmarkData: Data
    let snapshot: NoteFileSnapshot
}
