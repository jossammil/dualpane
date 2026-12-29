import SwiftData
import SwiftUI

/// The "Updates" rows in Settings.
struct UpdateSection: View {
    @Environment(AppSettings.self) private var settings
    @Environment(Updater.self) private var updater

    var body: some View {
        @Bindable var settings = settings
        Section {
            LabeledContent("Installed", value: updater.installed.summary)
            Picker("Get", selection: $settings.updateChannel) {
                ForEach(UpdateChannel.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Check automatically", isOn: $settings.checksForUpdates)

            switch updater.state {
            case .available(let info):
                NavigationLink {
                    UpdateDetailView(info: info)
                } label: {
                    Label("Get \(info.title)", systemImage: "arrow.down.circle.fill")
                        .foregroundStyle(.tint)
                }
            case .checking:
                HStack {
                    Text("Checking…")
                    Spacer()
                    ProgressView()
                }
            case .idle, .upToDate, .failed:
                Button("Check for Updates", systemImage: "arrow.clockwise") {
                    updater.check(channel: settings.updateChannel, force: true)
                }
            }
        } header: {
            Text("Updates")
        } footer: {
            switch updater.state {
            case .upToDate: Text("You have the newest build.")
            case .failed(let message): Text(message).foregroundStyle(.orange)
            case .idle, .checking, .available: EmptyView()
            }
        }
        .onChange(of: settings.updateChannel) { _, channel in
            updater.check(channel: channel, force: true)
        }
    }
}

/// What's new, and how to install it.
struct UpdateDetailView: View {
    let info: BuildInfo

    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Environment(Updater.self) private var updater
    @EnvironmentObject private var paneRuntimes: PaneRuntimeStore
    @State private var copiedLink = false

    var body: some View {
        let installers = updater.installers
        let changes = updater.installed.missingChanges(in: info)

        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(info.title)
                        .font(.title3.weight(.semibold))
                    Text("You have \(updater.installed.summary)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            if !changes.isEmpty {
                Section("What's New") {
                    ForEach(changes.prefix(12)) { change in
                        Text(change.summary)
                            .font(.subheadline)
                    }
                }
            }

            ForEach(installers) { installer in
                Section {
                    Button {
                        // Installing closes DualPane, so finish saving first.
                        Task {
                            await paneRuntimes.flushNotes()
                            try? modelContext.save()
                            updater.install(info, with: installer)
                        }
                    } label: {
                        Label(
                            installer == .liveContainer ? "Copy Link and Open LiveContainer" : "Update with \(installer.name)",
                            systemImage: "arrow.down.app.fill"
                        )
                        .font(.body.weight(.semibold))
                    }
                } footer: {
                    if installer == .liveContainer {
                        Text("In LiveContainer, tap + and choose Install from URL. Paste the link, then choose to replace DualPane. Your workspaces and notes are kept.")
                    }
                }
            }

            Section {
                Button("Download in Safari", systemImage: "safari") {
                    openURL(info.ipaURL)
                }
                Button(
                    copiedLink ? "Link Copied" : "Copy Download Link",
                    systemImage: copiedLink ? "checkmark" : "doc.on.doc"
                ) {
                    UIPasteboard.general.url = info.ipaURL
                    copiedLink = true
                }
            } header: {
                Text(installers.isEmpty ? "Install" : "Other Ways")
            } footer: {
                Text("Open the downloaded DualPane.ipa with the app you used to install DualPane, and replace the copy you have.")
            }
        }
        .navigationTitle("Update")
        .navigationBarTitleDisplayMode(.inline)
    }
}
