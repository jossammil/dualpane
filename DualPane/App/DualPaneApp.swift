import SwiftData
import SwiftUI

@main
struct DualPaneApp: App {
    @StateObject private var noteVaultStore: NoteVaultStore
    @State private var settings: AppSettings
    @State private var updater = Updater()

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
        if Self.usesTemporaryTestData {
            settings.checksForUpdates = false
        }
        _settings = State(initialValue: settings)
        _noteVaultStore = StateObject(wrappedValue: NoteVaultStore(defaults: defaults))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(noteVaultStore)
                .environment(settings)
                .environment(updater)
        }
        .modelContainer(
            for: [Workspace.self, PaneState.self],
            inMemory: Self.usesTemporaryTestData
        )
    }
}
