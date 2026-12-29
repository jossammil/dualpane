import PDFKit
import XCTest
@testable import DualPane

@MainActor
final class PDFLoaderTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makePDF(named name: String) throws -> URL {
        let url = directory.appending(path: name)
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 200, height: 200)).writePDF(to: url) { context in
            for _ in 0..<3 { context.beginPage() }
        }
        return url
    }

    func testOpensAPickedFile() async throws {
        let loader = PDFLoader()
        let bookmark = try PDFLoader.bookmark(for: try makePDF(named: "Paper.pdf"))
        let renewed = await loader.load(.bookmark(bookmark))

        XCTAssertEqual(loader.document?.pageCount, 3)
        XCTAssertNil(loader.error)
        XCTAssertNil(renewed)

        loader.release()
        XCTAssertNil(loader.document)
        XCTAssertNil(loader.fileURL)
    }

    func testMovedFileOpensAndRenewsItsPermission() async throws {
        let loader = PDFLoader()
        let url = try makePDF(named: "Before.pdf")
        let bookmark = try PDFLoader.bookmark(for: url)
        try FileManager.default.moveItem(at: url, to: directory.appending(path: "After.pdf"))
        let renewed = await loader.load(.bookmark(bookmark))

        XCTAssertEqual(loader.document?.pageCount, 3)
        XCTAssertNotNil(renewed)
    }

    func testProblemsAreExplained() async throws {
        let loader = PDFLoader()
        _ = await loader.load(.none)
        XCTAssertEqual(loader.error, .nothingChosen)
        _ = await loader.load(.missingPermission(fileName: "Paper.pdf"))
        XCTAssertEqual(loader.error, .needsPermission(fileName: "Paper.pdf"))
        _ = await loader.load(.stored(fileName: "Never saved.pdf"))
        XCTAssertEqual(loader.error, .unavailable)

        let textFile = directory.appending(path: "Text.pdf")
        try Data("not a PDF".utf8).write(to: textFile)
        _ = await loader.load(.bookmark(try PDFLoader.bookmark(for: textFile)))
        XCTAssertEqual(loader.error, .notPDF)
    }
}
