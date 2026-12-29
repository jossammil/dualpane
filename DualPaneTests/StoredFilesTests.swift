import XCTest
@testable import DualPane

final class StoredFilesTests: XCTestCase {
    private let files = StoredFiles(
        directory: FileManager.default.temporaryDirectory.appending(path: "Stored-\(UUID().uuidString)", directoryHint: .isDirectory)
    )

    override func tearDown() {
        try? FileManager.default.removeItem(at: files.directory)
    }

    private func addDownload(named name: String) throws -> String {
        let source = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try Data("content".utf8).write(to: source)
        return try files.add(movingFrom: source, name: name)
    }

    func testSameNameTwiceKeepsBothFiles() throws {
        XCTAssertEqual(try addDownload(named: "Paper.pdf"), "Paper.pdf")
        XCTAssertEqual(try addDownload(named: "Paper.pdf"), "Paper 2.pdf")
        XCTAssertEqual(Set(files.entries().map(\.name)), ["Paper.pdf", "Paper 2.pdf"])

        try files.delete("Paper.pdf")
        XCTAssertEqual(files.entries().map(\.name), ["Paper 2.pdf"])
    }

    func testDownloadsCannotLeaveTheirFolder() throws {
        let name = try addDownload(named: "../../Library/evil.pdf")
        XCTAssertEqual(files.url(for: name).deletingLastPathComponent().standardizedFileURL.path, files.directory.standardizedFileURL.path)
        XCTAssertEqual(files.entries().count, 1)
        XCTAssertEqual(StoredFiles.safeName(".."), "Download")
    }
}
