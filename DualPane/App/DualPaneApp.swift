import SwiftData
import SwiftUI

@main
struct DualPaneApp: App {
    @StateObject private var noteVaultStore: NoteVaultStore
    @StateObject private var paneRuntimes: PaneRuntimeStore
    @State private var settings: AppSettings
    @State private var updater: Updater
    private let modelContainer: ModelContainer

    // UI tests must never edit saved workspaces or a connected vault.
    static let usesTemporaryTestData: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--ui-testing")
        #else
        false
        #endif
    }()

    init() {
        let defaults: UserDefaults
        if Self.usesTemporaryTestData {
            defaults = UserDefaults(suiteName: "io.github.jossammil.dualpane.ui-tests.\(UUID().uuidString)")!
        } else {
            defaults = .standard
        }
        let settings = AppSettings(defaults: defaults)
        var updater = Updater()
        if Self.usesTemporaryTestData {
            settings.checksForUpdates = false
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-update") {
                settings.checksForUpdates = true
                updater = Updater(fetch: { _ in .uiTestSample })
            }
            #endif
        }
        _settings = State(initialValue: settings)
        _updater = State(initialValue: updater)
        let noteVaultStore = NoteVaultStore(defaults: defaults)
        _noteVaultStore = StateObject(wrappedValue: noteVaultStore)
        _paneRuntimes = StateObject(wrappedValue: PaneRuntimeStore(vaultStore: noteVaultStore))
        do {
            modelContainer = try Self.makeModelContainer()
        } catch {
            fatalError("The saved workspaces could not be opened: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(noteVaultStore)
                .environmentObject(paneRuntimes)
                .environment(settings)
                .environment(updater)
        }
        .modelContainer(modelContainer)
    }

    /// Names the file, which is SwiftData's usual one. Left to choose, SwiftData prefers an app
    /// group's folder, and inside LiveContainer that folder is shared with other apps.
    private static func makeModelContainer() throws -> ModelContainer {
        let configuration: ModelConfiguration
        if usesTemporaryTestData {
            configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        } else {
            let folder = URL.applicationSupportDirectory
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            configuration = ModelConfiguration(url: folder.appending(path: "default.store"))
        }
        return try ModelContainer(for: Workspace.self, PaneState.self, configurations: configuration)
    }
}

#if DEBUG
private extension BuildInfo {
    /// A newer build for UI tests, which don't use the internet.
    static let uiTestSample = BuildInfo(
        channel: "nightly",
        version: "9.0",
        build: 999,
        commit: "ui-test",
        date: "2026-01-01T00:00:00Z",
        ipaURL: URL(string: "https://example.invalid/DualPane.ipa")!,
        changes: [.init(commit: "ui-test", date: "2026-01-01T00:00:00Z", summary: "A sample change")]
    )
}
#endif
