import XCTest
@testable import DualPane

final class WebNavigationPolicyTests: XCTestCase {
    private func decide(_ address: String, tap: Bool = true) -> WebNavigationPolicy.Decision {
        WebNavigationPolicy.decide(for: URL(string: address), isUserTap: tap)
    }

    func testWebPagesLoadAndContactLinksOpenOutside() {
        XCTAssertEqual(decide("https://example.com", tap: false), .load)
        XCTAssertEqual(decide("about:blank", tap: false), .load)
        XCTAssertEqual(decide("mailto:someone@example.com"), .openOutside)
        XCTAssertEqual(decide("tel:123"), .openOutside)
    }

    func testOtherAppsOpenOnlyAfterATap() {
        XCTAssertEqual(decide("someapp://open"), .openOutside)
        XCTAssertEqual(decide("someapp://open", tap: false), .ignore)
        XCTAssertEqual(decide("file:///etc/hosts"), .ignore)
    }

    func testOnlyRealFailuresReplaceThePage() {
        XCTAssertNil(WebNavigationPolicy.failure(for: URLError(.cancelled)))
        XCTAssertNil(WebNavigationPolicy.failure(for: NSError(domain: "WebKitErrorDomain", code: 102)))
        XCTAssertEqual(WebNavigationPolicy.failure(for: URLError(.notConnectedToInternet)), .offline)
        XCTAssertEqual(WebNavigationPolicy.failure(for: URLError(.serverCertificateUntrusted)), .secureConnectionFailed)
        XCTAssertEqual(WebNavigationPolicy.failure(for: URLError(.cannotFindHost)), .unavailable)
    }

    func testSplitFramesFillTheSpace() {
        let bounds = CGRect(x: 0, y: 0, width: 401, height: 801)
        let portrait = SplitPaneLayout.frames(in: bounds, isLandscape: false, fraction: 0.25)
        XCTAssertEqual(portrait.first, CGRect(x: 0, y: 0, width: 401, height: 200))
        XCTAssertEqual(portrait.divider, CGRect(x: 0, y: 200, width: 401, height: 1))
        XCTAssertEqual(portrait.second, CGRect(x: 0, y: 201, width: 401, height: 600))

        let landscape = SplitPaneLayout.frames(in: bounds, isLandscape: true, fraction: 0.5)
        XCTAssertEqual(landscape.second, CGRect(x: 201, y: 0, width: 200, height: 801))
    }
}
