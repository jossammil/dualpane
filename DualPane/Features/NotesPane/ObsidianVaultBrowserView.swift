import SwiftUI

struct ObsidianVaultBrowserView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vaultStore: NoteVaultStore
    let openNote: (VaultNote) -> Void

    @State private var notes: [VaultNote] = []
    @State private var searchText = ""
    @State private var isLoading = true
    @State private var showsCreatePrompt = false
    @State private var newNoteName = ""
    @State private var errorMessage: String?

    private var filteredNotes: [VaultNote] {
        guard !searchText.isEmpty else { return notes }
        return notes.filter {
            $0.relativePath.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView("Reading vault…")
                } else if notes.isEmpty {
                    ContentUnavailableView {
                        Label("No Markdown Notes", systemImage: "doc.text.magnifyingglass")
                    } description: {
                        Text("Create a note here or add Markdown files to this Obsidian vault.")
                    } actions: {
                        Button("New Note") { beginCreatingNote() }
                            .buttonStyle(.borderedProminent)
                    }
                } else if filteredNotes.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    List(filteredNotes) { note in
                        Button {
                            openNote(note)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Label(note.displayName, systemImage: "doc.text")
                                    .foregroundStyle(.primary)
                                if let folderName = note.folderName {
                                    Text(folderName)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityLabel("Open \(note.relativePath)")
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle(vaultStore.vaultName ?? "Obsidian Vault")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Search Markdown notes")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button(action: reload) {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    Button(action: beginCreatingNote) {
                        Label("New Note", systemImage: "square.and.pencil")
                    }
                }
            }
        }
        .task(id: vaultStore.folderBookmarkData) {
            await loadNotes()
        }
        .alert("New Vault Note", isPresented: $showsCreatePrompt) {
            TextField("Note name", text: $newNoteName)
            Button("Cancel", role: .cancel) {}
            Button("Create") { createNote() }
                .disabled(newNoteName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("The note will be created as a Markdown file at the root of this vault.")
        }
        .alert("Could Not Access Vault", isPresented: errorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "The vault could not be opened.")
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private func beginCreatingNote() {
        newNoteName = ""
        showsCreatePrompt = true
    }

    private func reload() {
        Task { await loadNotes() }
    }

    @MainActor
    private func loadNotes() async {
        guard let bookmarkData = vaultStore.folderBookmarkData else {
            notes = []
            isLoading = false
            return
        }

        isLoading = true
        do {
            notes = try await Task.detached(priority: .userInitiated) {
                try NoteFileService.vaultNotes(folderBookmarkData: bookmarkData)
            }.value
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func createNote() {
        guard let bookmarkData = vaultStore.folderBookmarkData else { return }
        let proposedName = newNoteName
        Task { @MainActor in
            do {
                let note = try await Task.detached(priority: .userInitiated) {
                    try NoteFileService.createVaultNote(
                        folderBookmarkData: bookmarkData,
                        named: proposedName
                    )
                }.value
                openNote(note)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
