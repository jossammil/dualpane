import XCTest
@testable import DualPane

final class URLNormalizerTests: XCTestCase {
    func testAddsHTTPSForDomain() throws {
        let result = URLNormalizer.resolve("example.com/reference")
        guard case .url(let url) = result else {
            return XCTFail("Expected a URL")
        }
        XCTAssertEqual(url.absoluteString, "https://example.com/reference")
    }

    func testRecognizesDomainWithPort() throws {
        let result = URLNormalizer.resolve("example.com:8080/reference")
        guard case .url(let url) = result else {
            return XCTFail("Expected a URL")
        }
        XCTAssertEqual(url.absoluteString, "https://example.com:8080/reference")
    }

    func testSearchesForPlainText() throws {
        let result = URLNormalizer.resolve("swift data guide")
        guard case .url(let url) = result else {
            return XCTFail("Expected a search URL")
        }
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.host, "www.google.com")
        XCTAssertEqual(components.path, "/search")
        XCTAssertEqual(components.queryItems?.first?.name, "q")
        XCTAssertEqual(components.queryItems?.first?.value, "swift data guide")
    }

    func testRejectsInvalidExplicitURL() {
        XCTAssertEqual(URLNormalizer.resolve("https://"), .invalid)
        XCTAssertEqual(URLNormalizer.resolve("ftp://example.com"), .invalid)
        XCTAssertEqual(URLNormalizer.resolve("  "), .invalid)
    }
}
