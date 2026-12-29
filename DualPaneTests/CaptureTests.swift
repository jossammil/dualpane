import XCTest
@testable import DualPane

final class CaptureTests: XCTestCase {
    private let date = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 23))!

    func testWebCaptureQuotesTextAndLinksToThePage() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/a_(b)"))
        var capture = Capture(text: "  First\n\n Second ", source: .web(title: "A [title]", url: url), date: date)
        XCTAssertEqual(
            capture.markdown,
            "> First\n>\n> Second\n\nSource: [A \\[title\\]](https://example.com/a_%28b%29) · 2026-03-09"
        )
        capture.comment = " Check this. \n"
        XCTAssertTrue(capture.markdown.hasSuffix("2026-03-09\n\nCheck this."))
    }

    func testPDFCaptureNamesFileAndPage() {
        let capture = Capture(text: "Text", source: .pdf(fileName: "Paper.pdf", pages: "pages 4–5"), date: date)
        XCTAssertEqual(capture.markdown, "> Text\n\nSource: Paper.pdf, pages 4–5 · 2026-03-09")
    }
}
