import XCTest
@testable import DualPane

@MainActor
final class UpdaterTests: XCTestCase {
    private func makeInfo(build: Int, commits: [String]) -> BuildInfo {
        BuildInfo(
            channel: "nightly",
            version: "1.1.0",
            build: build,
            commit: commits[0],
            date: "2026-12-29T00:00:00Z",
            ipaURL: URL(string: "https://github.com/jossammil/dualpane/releases/download/nightly/DualPane.ipa")!,
            changes: commits.map { .init(commit: $0, date: "2026-12-29T00:00:00Z", summary: "Change \($0)") }
        )
    }

    private func makeInstalled(build: Int, commit: String) -> InstalledBuild {
        InstalledBuild(version: "1.1.0", build: build, commit: commit, channel: .nightly)
    }

    func testOnlyOffersBuildsNewerThanTheInstalledOne() {
        let info = makeInfo(build: 10, commits: ["ccc", "bbb", "aaa"])

        XCTAssertTrue(makeInstalled(build: 8, commit: "aaa").isOlder(than: info))
        XCTAssertFalse(makeInstalled(build: 11, commit: "ddd").isOlder(than: info))
        XCTAssertFalse(makeInstalled(build: 9, commit: "ccc").isOlder(than: info), "Same commit, rebuilt")
        XCTAssertTrue(makeInstalled(build: 99, commit: "dev").isOlder(than: info), "Xcode builds can move to a published one")
    }

    func testWhatsNewStopsAtTheInstalledCommit() {
        let info = makeInfo(build: 10, commits: ["ccc", "bbb", "aaa"])

        XCTAssertEqual(makeInstalled(build: 8, commit: "aaa").missingChanges(in: info).map(\.commit), ["ccc", "bbb"])
        XCTAssertEqual(makeInstalled(build: 1, commit: "older").missingChanges(in: info).count, 3)
    }

    func testCheckReportsAvailableUpToDateAndFailed() async {
        let info = makeInfo(build: 10, commits: ["ccc", "bbb"])

        let old = Updater(installed: makeInstalled(build: 9, commit: "bbb"), fetch: { _ in info })
        old.check(channel: .nightly)
        await old.waitForCheck()
        XCTAssertEqual(old.availableBuild, info)

        let current = Updater(installed: makeInstalled(build: 10, commit: "ccc"), fetch: { _ in info })
        current.check(channel: .nightly)
        await current.waitForCheck()
        XCTAssertEqual(current.state, .upToDate)

        let offline = Updater(
            installed: makeInstalled(build: 9, commit: "bbb"),
            fetch: { _ in throw Updater.CheckError.nothingPublished }
        )
        offline.check(channel: .stable)
        await offline.waitForCheck()
        XCTAssertEqual(offline.state, .failed("Nothing has been published for this choice yet."))
    }

    func testAutomaticChecksAreSpacedOutButRetryAfterFailure() async {
        let counter = CallCounter()
        let info = makeInfo(build: 10, commits: ["ccc"])
        let updater = Updater(installed: makeInstalled(build: 9, commit: "bbb"), fetch: { _ in
            if await counter.next() == 1 { throw URLError(.notConnectedToInternet) }
            return info
        })

        updater.check(channel: .nightly)
        await updater.waitForCheck()
        updater.check(channel: .nightly)
        await updater.waitForCheck()
        updater.check(channel: .nightly)
        await updater.waitForCheck()
        var calls = await counter.count
        XCTAssertEqual(calls, 2)

        updater.check(channel: .nightly, force: true)
        await updater.waitForCheck()
        calls = await counter.count
        XCTAssertEqual(calls, 3)
    }

    func testStoreInstallLinkKeepsTheWholeDownloadURL() throws {
        let ipaURL = makeInfo(build: 1, commits: ["a"]).ipaURL
        let link = try XCTUnwrap(Updater.storeInstallURL(scheme: "sidestore", ipaURL: ipaURL))
        let components = try XCTUnwrap(URLComponents(url: link, resolvingAgainstBaseURL: false))

        XCTAssertEqual(components.scheme, "sidestore")
        XCTAssertEqual(components.host, "install")
        XCTAssertEqual(components.queryItems?.first?.value, ipaURL.absoluteString)
    }

    func testSettingsFollowTheChannelTheAppWasBuiltFor() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "UpdaterTests.\(UUID().uuidString)"))
        var installed = makeInstalled(build: 1, commit: "a")
        installed.channel = .stable

        let settings = AppSettings(defaults: defaults, installed: installed)
        XCTAssertEqual(settings.updateChannel, .stable)
        XCTAssertTrue(settings.checksForUpdates)

        settings.updateChannel = .nightly
        settings.checksForUpdates = false
        let reloaded = AppSettings(defaults: defaults, installed: installed)
        XCTAssertEqual(reloaded.updateChannel, .nightly)
        XCTAssertFalse(reloaded.checksForUpdates)
    }
}

private actor CallCounter {
    private(set) var count = 0

    func next() -> Int {
        count += 1
        return count
    }
}
