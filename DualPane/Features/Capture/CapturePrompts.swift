import SwiftUI

extension View {
    /// The questions and confirmations that go with adding selected text to a note.
    func capturePrompts(for session: WorkspaceSession) -> some View {
        modifier(CapturePrompts(session: session))
    }
}

private struct CapturePrompts: ViewModifier {
    @Bindable var session: WorkspaceSession
    @EnvironmentObject private var vaultStore: NoteVaultStore
    @State private var captureForVault: WorkspaceSession.PendingCapture?

    func body(content: Content) -> some View {
        content
            .sheet(item: $session.captureNeedingComment) { pending in
                CaptureCommentView(text: pending.capture.text) { comment in
                    var commented = pending
                    commented.capture.comment = comment
                    session.deliver(commented)
                }
            }
            .confirmationDialog(
                "Add to which note?",
                isPresented: Binding(
                    get: { session.captureNeedingNote != nil },
                    set: { if !$0 { session.captureNeedingNote = nil } }
                ),
                titleVisibility: .visible,
                presenting: session.captureNeedingNote
            ) { pending in
                let otherPane = session.otherPane(than: pending.paneID)
                Button("Note in \(session.label(for: otherPane))") { session.deliverToOtherPane(pending) }
                if vaultStore.isConnected {
                    Button("Choose from \(vaultStore.vaultName ?? "Vault")…") { captureForVault = pending }
                }
                Button("Cancel", role: .cancel) {}
            } message: { pending in
                Text("\(session.label(for: session.otherPane(than: pending.paneID))) isn’t showing a note right now.")
            }
            .sheet(item: $captureForVault) { pending in
                ObsidianVaultBrowserView(vaultStore: vaultStore, title: "Add to Note") { note in
                    session.deliver(pending, toVaultNote: note)
                }
            }
    }
}

private struct CaptureCommentView: View {
    @Environment(\.dismiss) private var dismiss
    let text: String
    let add: (String) -> Void

    @State private var comment = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Comment", text: $comment, axis: .vertical)
                        .lineLimit(2...6)
                        .focused($isFocused)
                }
                Section("Selected Text") {
                    Text(text)
                        .lineLimit(6)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Add to Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        dismiss()
                        add(comment)
                    }
                }
            }
            .onAppear { isFocused = true }
        }
        .presentationDetents([.medium, .large])
    }
}
