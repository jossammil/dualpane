import SwiftUI

/// Lists a vault's notes, to open one or to choose where captured text goes.
struct ObsidianVaultBrowserView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vaultStore: NoteVaultStore
    var title: String?
    let choose: (VaultNote) -> Void

    @State private var searchText = ""
    @State private var isLoading = false
    @State private var showsCreatePrompt = false
    @State private var newNoteName = ""
    @State private var errorMessage: String?

    private var notes: [VaultNote] { vaultStore.notes ?? [] }

    private var recentNotes: [VaultNote] {
        notes
            .filter { $0.modificationDate != nil }
            .sorted { ($0.modificationDate ?? .distantPast) > ($1.modificationDate ?? .distantPast) }
            .prefix(5)
            .map { $0 }
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title ?? vaultStore.vaultName ?? "Obsidian Vault")
                .navigationBarTitleDisplayMode(.inline)
                .searchable(text: $searchText, prompt: "Search notes by name")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button(action: beginCreatingNote) {
                            Label("New Note", systemImage: "square.and.pencil")
                        }
                    }
                }
        }
        .task(id: vaultStore.folderBookmarkData) { await refresh() }
        .alert("New Vault Note", isPresented: $showsCreatePrompt) {
            TextField("Note name", text: $newNoteName)
            Button("Cancel", role: .cancel) {}
            Button("Create", action: createNote)
        } message: {
            Text("The note is created at the top level of this vault.")
        }
        .alert("Could Not Access Vault", isPresented: errorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    @ViewBuilder
    private var content: some View {
        if vaultStore.notes == nil, isLoading {
            ProgressView("Reading vault…")
        } else if notes.isEmpty {
            ContentUnavailableView {
                Label("No Notes", systemImage: "doc.text.magnifyingglass")
            } description: {
                Text("Create a note here, or add Markdown files to this vault.")
            } actions: {
                Button("New Note", action: beginCreatingNote)
                    .buttonStyle(.borderedProminent)
            }
        } else {
            noteList
        }
    }

    @ViewBuilder
    private var noteList: some View {
        let matches = searchText.isEmpty
            ? notes
            : notes.filter { $0.relativePath.localizedStandardContains(searchText) }
        if matches.isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else {
            List {
                if searchText.isEmpty, notes.count > 10 {
                    Section("Recent") { ForEach(recentNotes, content: row) }
                    Section("All Notes") { ForEach(matches, content: row) }
                } else {
                    ForEach(matches, content: row)
                }
            }
            .listStyle(.plain)
            .refreshable { await refresh() }
        }
    }

    private func row(_ note: VaultNote) -> some View {
        Button {
            select(note)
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
        .accessibilityLabel(note.relativePath)
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    private func select(_ note: VaultNote) {
        dismiss()
        choose(note)
    }

    private func beginCreatingNote() {
        // Searching for a note that doesn't exist yet is a common way to start one.
        newNoteName = searchText
        showsCreatePrompt = true
    }

    private func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await vaultStore.refreshNotes()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func createNote() {
        let name = newNoteName
        Task {
            do {
                select(try await vaultStore.createNote(named: name))
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
