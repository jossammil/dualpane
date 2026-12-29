import Foundation
import Observation
import UIKit

/// What GitHub publishes next to each build as `build.json`.
struct BuildInfo: Codable, Equatable, Sendable {
    struct Change: Codable, Equatable, Identifiable, Sendable {
        var commit: String
        var date: String
        var summary: String
        var id: String { commit }
    }

    var channel: String
    var version: String
    var build: Int
    var commit: String
    var date: String
    var ipaURL: URL
    var changes: [Change]

    var title: String {
        channel == UpdateChannel.stable.rawValue ? "DualPane \(version)" : "Nightly build \(build)"
    }
}

enum UpdateChannel: String, CaseIterable, Identifiable, Sendable {
    case nightly
    case stable

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nightly: "Nightly (every change)"
        case .stable: "Releases only"
        }
    }

    var buildInfoURL: URL {
        switch self {
        case .nightly: URL(string: "https://github.com/jossammil/dualpane/releases/download/nightly/build.json")!
        case .stable: URL(string: "https://github.com/jossammil/dualpane/releases/latest/download/build.json")!
        }
    }
}

/// The copy of DualPane that's running.
struct InstalledBuild: Equatable, Sendable {
    var version: String
    var build: Int
    var commit: String
    /// The channel this copy was built for, so a nightly build follows nightlies.
    var channel: UpdateChannel?

    static let current: InstalledBuild = {
        let info = Bundle.main.infoDictionary
        return InstalledBuild(
            version: info?["CFBundleShortVersionString"] as? String ?? "?",
            build: Int(info?["CFBundleVersion"] as? String ?? "") ?? 0,
            commit: info?["DualPaneCommit"] as? String ?? "dev",
            channel: UpdateChannel(rawValue: info?["DualPaneChannel"] as? String ?? "")
        )
    }()

    /// Built in Xcode rather than by GitHub.
    var isDevelopmentBuild: Bool { commit.isEmpty || commit == "dev" }

    var summary: String {
        if isDevelopmentBuild { return "\(version) (development)" }
        return channel == .stable ? "\(version) (build \(build))" : "Nightly \(build) · \(commit.prefix(7))"
    }

    func isOlder(than info: BuildInfo) -> Bool {
        info.commit != commit && (isDevelopmentBuild || info.build > build)
    }

    /// The changes in `info` that this copy doesn't have yet.
    func missingChanges(in info: BuildInfo) -> [BuildInfo.Change] {
        guard let index = info.changes.firstIndex(where: { $0.commit == commit }) else {
            return info.changes
        }
        return Array(info.changes[..<index])
    }
}

/// Checks GitHub for a newer build and hands it to whatever installed the app.
///
/// iOS doesn't let an app replace itself, so LiveContainer, SideStore or AltStore does the
/// installing. This finds the build and opens the right one.
@MainActor
@Observable
final class Updater {
    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(BuildInfo)
        case failed(String)
    }

    enum Installer: String, Identifiable {
        case liveContainer
        case sideStore
        case altStore

        var id: String { rawValue }

        var name: String {
            switch self {
            case .liveContainer: "LiveContainer"
            case .sideStore: "SideStore"
            case .altStore: "AltStore"
            }
        }
    }

    enum CheckError: LocalizedError, Equatable {
        case nothingPublished
        case serverError(Int)
        case unreadable

        var errorDescription: String? {
            switch self {
            case .nothingPublished: "Nothing has been published for this choice yet."
            case .serverError(let code): "GitHub answered with error \(code). Try again later."
            case .unreadable: "The update information couldn't be read."
            }
        }
    }

    typealias Fetch = @Sendable (URL) async throws -> BuildInfo

    private(set) var state = State.idle
    private(set) var lastChecked: Date?

    let installed: InstalledBuild

    @ObservationIgnored private let fetch: Fetch
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var checkedChannel: UpdateChannel?

    private static let timeBetweenChecks: TimeInterval = 6 * 3600

    init(
        installed: InstalledBuild = .current,
        fetch: @escaping Fetch = { try await Updater.fetchBuildInfo(from: $0) }
    ) {
        self.installed = installed
        self.fetch = fetch
    }

    var availableBuild: BuildInfo? {
        if case .available(let info) = state { info } else { nil }
    }

    // MARK: Checking

    /// Checks for a new build. Without `force`, does nothing if this run already checked recently.
    func check(channel: UpdateChannel, force: Bool = false) {
        if !force, checkedChannel == channel, let lastChecked,
           Date.now.timeIntervalSince(lastChecked) < Self.timeBetweenChecks {
            return
        }
        task?.cancel()
        checkedChannel = channel
        state = .checking
        task = Task { [weak self, fetch] in
            let result: Result<BuildInfo, Error>
            do {
                result = .success(try await fetch(channel.buildInfoURL))
            } catch {
                result = .failure(error)
            }
            guard let self, !Task.isCancelled else { return }
            finishCheck(result)
        }
    }

    /// Waits for a check that's under way.
    func waitForCheck() async {
        await task?.value
    }

    private func finishCheck(_ result: Result<BuildInfo, Error>) {
        switch result {
        case .success(let info):
            lastChecked = .now
            state = installed.isOlder(than: info) ? .available(info) : .upToDate
        case .failure(let error):
            // Try again next time the app opens instead of waiting out the interval.
            checkedChannel = nil
            state = .failed(error.localizedDescription)
        }
    }

    nonisolated static func fetchBuildInfo(from url: URL) async throws -> BuildInfo {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("DualPane", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        if status == 404 { throw CheckError.nothingPublished }
        guard (200..<300).contains(status) else { throw CheckError.serverError(status) }
        guard let info = try? JSONDecoder().decode(BuildInfo.self, from: data) else {
            throw CheckError.unreadable
        }
        return info
    }

    // MARK: Installing

    /// LiveContainer sets this for the apps it runs.
    static var isInLiveContainer: Bool { getenv("LC_HOME_PATH") != nil }

    /// "livecontainer", or "livecontainer2" for a second copy of LiveContainer.
    private static var liveContainerScheme: String {
        let selector = NSSelectorFromString("lcAppUrlScheme")
        if UserDefaults.responds(to: selector),
           let scheme = (UserDefaults.self as AnyObject).perform(selector)?.takeUnretainedValue() as? String,
           !scheme.isEmpty {
            return scheme
        }
        return "livecontainer"
    }

    /// The apps on this iPhone that can install the update, best first.
    var installers: [Installer] {
        // Inside LiveContainer, a store would install a second, separate copy.
        if Self.isInLiveContainer { return [.liveContainer] }
        var found: [Installer] = []
        if UIApplication.shared.canOpenURL(URL(string: "sidestore://")!) { found.append(.sideStore) }
        if UIApplication.shared.canOpenURL(URL(string: "altstore://")!) { found.append(.altStore) }
        return found
    }

    /// Opens `installer` with the new build. Save everything first: LiveContainer closes DualPane.
    func install(_ info: BuildInfo, with installer: Installer) {
        let url: URL?
        switch installer {
        case .liveContainer:
            // LiveContainer refuses install links from an app it's running, so copy the link
            // and switch back to its app list.
            UIPasteboard.general.url = info.ipaURL
            url = URL(string: "\(Self.liveContainerScheme)://livecontainer-launch?bundle-name=ui")
        case .sideStore:
            url = Self.storeInstallURL(scheme: "sidestore", ipaURL: info.ipaURL)
        case .altStore:
            url = Self.storeInstallURL(scheme: "altstore", ipaURL: info.ipaURL)
        }
        if let url { UIApplication.shared.open(url) }
    }

    nonisolated static func storeInstallURL(scheme: String, ipaURL: URL) -> URL? {
        let encoded = ipaURL.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        return encoded.flatMap { URL(string: "\(scheme)://install?url=\($0)") }
    }
}
