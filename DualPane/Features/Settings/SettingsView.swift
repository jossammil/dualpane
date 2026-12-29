import SwiftData
import SwiftUI
import WebKit

/// App-wide settings. Shown inside a navigation stack.
struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var vaultStore: NoteVaultStore
    @EnvironmentObject private var paneRuntimes: PaneRuntimeStore

    @State private var backupDocument: BackupDocument?
    @State private var showsBackupExporter = false
    @State private var showsBackupImporter = false
    @State private var showsVaultImporter = false
    @State private var showsWebsiteDataConfirmation = false
    @State private var message: Message?

    var body: some View {
        Form {
            UpdateSection()
            vaultSection
            backupSection
            filesSection
            websiteSection
            aboutSection
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .alert(message?.title ?? "", isPresented: messageBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message?.text ?? "")
        }
    }

    private var vaultSection: some View {
        Section {
            if vaultStore.isConnected {
                LabeledContent("Vault", value: vaultStore.vaultName ?? "")
                Button("Change Vault…") { showsVaultImporter = true }
                Button("Disconnect Vault", role: .destructive, action: vaultStore.disconnect)
            } else {
                Button("Connect Obsidian Vault…") { showsVaultImporter = true }
            }
        } header: {
            Text("Obsidian")
        } footer: {
            Text("Choose the named vault folder inside iCloud Drive › Obsidian.")
        }
        .fileImporter(isPresented: $showsVaultImporter, allowedContentTypes: [.folder]) { result in
            do {
                try vaultStore.connect(to: result.get())
            } catch {
                report(error, title: "Could Not Connect Vault")
            }
        }
    }

    private var backupSection: some View {
        Section {
            Button("Back Up…", systemImage: "square.and.arrow.up", action: beginBackup)
                .fileExporter(
                    isPresented: $showsBackupExporter,
                    document: backupDocument,
                    contentType: .json,
                    defaultFilename: "DualPane Backup \(Date.now.formatted(.iso8601.year().month().day()))"
                ) { result in
                    backupDocument = nil
                    if case .failure(let error) = result { report(error, title: "Could Not Back Up") }
                }
            Button("Restore…", systemImage: "square.and.arrow.down") { showsBackupImporter = true }
                .fileImporter(isPresented: $showsBackupImporter, allowedContentTypes: [.json], onCompletion: restore)
        } header: {
            Text("Backup")
        } footer: {
            Text("A backup holds your workspaces, notes and web addresses. Restoring adds them next to what you have. PDFs and linked files aren't included, so those panes will ask you to choose the file again.")
        }
    }

    private var filesSection: some View {
        Section {
            NavigationLink("Downloads") { DownloadsView() }
        } header: {
            Text("Files")
        } footer: {
            Text("Files saved from websites, and PDFs you kept a copy of.")
        }
    }

    private var websiteSection: some View {
        Section {
            Button("Clear Website Data", role: .destructive) { showsWebsiteDataConfirmation = true }
                .confirmationDialog(
                    "Clear website data?",
                    isPresented: $showsWebsiteDataConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Clear Website Data", role: .destructive, action: clearWebsiteData)
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This signs you out of websites you use in DualPane.")
                }
        } header: {
            Text("Websites")
        }
    }

    private var aboutSection: some View {
        Section("About") {
            Link("DualPane on GitHub", destination: URL(string: "https://github.com/jossammil/dualpane")!)
        }
    }

    private func beginBackup() {
        do {
            paneRuntimes.keepUnsavedNotes()
            try modelContext.save()
            let workspaces = try modelContext.fetch(FetchDescriptor<Workspace>(sortBy: [SortDescriptor(\.createdAt)]))
            backupDocument = BackupDocument(data: try WorkspaceBackup(workspaces: workspaces).encoded())
            showsBackupExporter = true
        } catch {
            report(error, title: "Could Not Back Up")
        }
    }

    private func restore(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let hasAccess = url.startAccessingSecurityScopedResource()
            defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
            let workspaces = try WorkspaceBackup(data: Data(contentsOf: url)).makeWorkspaces()
            workspaces.forEach(modelContext.insert)
            try modelContext.save()
            message = Message(
                title: "Backup Restored",
                text: workspaces.count == 1 ? "1 workspace was added." : "\(workspaces.count) workspaces were added."
            )
        } catch {
            report(error, title: "Could Not Restore")
        }
    }

    private func clearWebsiteData() {
        Task {
            await WKWebsiteDataStore.default().removeData(
                ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                modifiedSince: .distantPast
            )
            message = Message(title: "Website Data Cleared", text: "Reload open pages to see the change.")
        }
    }

    private func report(_ error: Error, title: String) {
        guard (error as? CocoaError)?.code != .userCancelled else { return }
        message = Message(title: title, text: error.localizedDescription)
    }

    private var messageBinding: Binding<Bool> {
        Binding(get: { message != nil }, set: { if !$0 { message = nil } })
    }

    private struct Message {
        let title: String
        let text: String
    }
}
