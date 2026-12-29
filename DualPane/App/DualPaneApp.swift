import SwiftData
import SwiftUI

@main
struct DualPaneApp: App {
    @StateObject private var noteVaultStore: NoteVaultStore

    // Device UI tests must never edit the user's workspaces or connected vault.
    private static var usesTemporaryTestData: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--ui-testing")
        #else
        false
        #endif
    }

    init() {
        let defaults: UserDefaults
        if Self.usesTemporaryTestData {
            defaults = UserDefaults(suiteName: "io.github.jossammil.dualpane.ui-tests.\(UUID().uuidString)")!
        } else {
            defaults = .standard
        }
        _noteVaultStore = StateObject(wrappedValue: NoteVaultStore(defaults: defaults))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(noteVaultStore)
        }
        .modelContainer(
            for: [Workspace.self, PaneState.self],
            inMemory: Self.usesTemporaryTestData
        )
    }
}
