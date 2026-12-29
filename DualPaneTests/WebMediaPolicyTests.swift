import WebKit
import XCTest
@testable import DualPane

@MainActor
final class WebMediaPolicyTests: XCTestCase {
    func testWebPaneConstrainsVideoPlaybackToItsWebView() {
        let controller = WebViewController()
        let configuration = controller.webView.configuration

        XCTAssertTrue(configuration.allowsInlineMediaPlayback)
        XCTAssertFalse(configuration.allowsPictureInPictureMediaPlayback)
        XCTAssertFalse(configuration.preferences.isElementFullscreenEnabled)

        let scripts = configuration.userContentController.userScripts
        let inlineScript = scripts.first { $0.source == WebMediaPolicy.inlineVideoScript }
        XCTAssertNotNil(inlineScript)
        XCTAssertEqual(inlineScript?.injectionTime, .atDocumentStart)
        XCTAssertEqual(inlineScript?.isForMainFrameOnly, false)
    }

    func testInlineVideoScriptCoversExistingAndDynamicVideoElements() {
        let script = WebMediaPolicy.inlineVideoScript

        XCTAssertTrue(script.contains("querySelectorAll('video')"))
        XCTAssertTrue(script.contains("MutationObserver"))
        XCTAssertTrue(script.contains("if (!video.playsInline)"))
        XCTAssertTrue(script.contains("video.playsInline = true"))
        XCTAssertTrue(script.contains("webkit-playsinline"))
    }

    func testPageContainingVideoCompletesNavigation() {
        let controller = WebViewController()
        let navigationFinished = expectation(description: "Video page finished loading")
        let navigationProbe = VideoPageNavigationProbe(expectation: navigationFinished)
        controller.webView.navigationDelegate = navigationProbe

        controller.webView.loadHTMLString(
            "<html><body><video></video><p>Loaded</p></body></html>",
            baseURL: nil
        )

        // Starting WebKit for the first time can take a while on a busy build machine.
        wait(for: [navigationFinished], timeout: 60)
        XCTAssertTrue(navigationProbe.didFinish)
        controller.webView.stopLoading()
    }
}

@MainActor
private final class VideoPageNavigationProbe: NSObject, WKNavigationDelegate {
    private let expectation: XCTestExpectation
    private(set) var didFinish = false

    init(expectation: XCTestExpectation) {
        self.expectation = expectation
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        didFinish = true
        expectation.fulfill()
    }
}
