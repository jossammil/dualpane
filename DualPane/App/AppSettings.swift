import Foundation
import Observation

/// Choices that apply to the whole app rather than to one workspace.
@MainActor
@Observable
final class AppSettings {
    var updateChannel: UpdateChannel {
        didSet { defaults.set(updateChannel.rawValue, forKey: "updateChannel") }
    }

    var checksForUpdates: Bool {
        didSet { defaults.set(checksForUpdates, forKey: "checksForUpdates") }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, installed: InstalledBuild = .current) {
        self.defaults = defaults
        updateChannel = UpdateChannel(rawValue: defaults.string(forKey: "updateChannel") ?? "")
            ?? installed.channel
            ?? .nightly
        checksForUpdates = defaults.object(forKey: "checksForUpdates") as? Bool ?? true
    }
}
