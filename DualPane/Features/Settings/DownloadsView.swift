import QuickLook
import SwiftUI

/// The files DualPane keeps itself.
struct DownloadsView: View {
    @State private var files: [StoredFiles.Entry] = []
    @State private var previewedFile: URL?
    @State private var errorMessage: String?

    var body: some View {
        List {
            ForEach(files) { file in
                Button {
                    previewedFile = StoredFiles.shared.url(for: file.name)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(file.name)
                            .foregroundStyle(.primary)
                        Text("\(file.size.formatted(.byteCount(style: .file))) · \(file.modified.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .contextMenu { ShareLink(item: StoredFiles.shared.url(for: file.name)) }
            }
            .onDelete(perform: delete)
        }
        .overlay {
            if files.isEmpty {
                ContentUnavailableView(
                    "No Downloads",
                    systemImage: "arrow.down.circle",
                    description: Text("Files you save from websites appear here.")
                )
            }
        }
        .navigationTitle("Downloads")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if !files.isEmpty { EditButton() } }
        .quickLookPreview($previewedFile)
        .onAppear { files = StoredFiles.shared.entries() }
        .alert("Could Not Delete", isPresented: errorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    private func delete(at offsets: IndexSet) {
        do {
            for index in offsets { try StoredFiles.shared.delete(files[index].name) }
        } catch {
            errorMessage = error.localizedDescription
        }
        files = StoredFiles.shared.entries()
    }
}
