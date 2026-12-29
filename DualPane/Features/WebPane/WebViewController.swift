import Combine
import Foundation
import WebKit

enum WebMediaPolicy {
    static let inlineVideoScript = #"""
    (() => {
        const keepInline = (video) => {
            if (!(video instanceof HTMLVideoElement)) return;
            if (!video.hasAttribute('playsinline')) {
                video.setAttribute('playsinline', '');
            }
            if (!video.hasAttribute('webkit-playsinline')) {
                video.setAttribute('webkit-playsinline', '');
            }
            if (!video.playsInline) {
                video.playsInline = true;
            }
        };

        const scan = (root) => {
            keepInline(root);
            if (root.querySelectorAll) {
                root.querySelectorAll('video').forEach(keepInline);
            }
        };

        scan(document);
        new MutationObserver((changes) => {
            changes.forEach((change) => {
                if (change.type === 'attributes') {
                    keepInline(change.target);
                } else {
                    change.addedNodes.forEach(scan);
                }
            });
        }).observe(document.documentElement, {
            attributes: true,
            attributeFilter: ['playsinline', 'webkit-playsinline'],
            childList: true,
            subtree: true
        });
    })();
    """#

    static func apply(to configuration: WKWebViewConfiguration) {
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = false
        configuration.preferences.isElementFullscreenEnabled = false
        configuration.userContentController.addUserScript(
            WKUserScript(
                source: inlineVideoScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
        )
    }
}

enum WebLoadFailure: Equatable {
    case offline
    case invalidAddress
    case secureConnectionFailed
    case unavailable

    var title: String {
        switch self {
        case .offline: "You’re Offline"
        case .invalidAddress: "Invalid Address"
        case .secureConnectionFailed: "Secure Connection Failed"
        case .unavailable: "Page Could Not Load"
        }
    }

    var message: String {
        switch self {
        case .offline:
            "Check your internet connection, then try again."
        case .invalidAddress:
            "Enter a complete website address or a search phrase."
        case .secureConnectionFailed:
            "The website’s secure connection could not be verified. Try Safari or contact the site owner."
        case .unavailable:
            "The site may be unavailable or incompatible with the in-app browser."
        }
    }
}

@MainActor
final class WebViewController: NSObject, ObservableObject {
    let webView: WKWebView

    @Published private(set) var currentURLString: String?
    @Published private(set) var pageTitle: String?
    @Published private(set) var isLoading = false
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var failure: WebLoadFailure?

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        WebMediaPolicy.apply(to: configuration)
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = true
    }

    func load(_ url: URL) {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            failure = .invalidAddress
            return
        }
        failure = nil
        webView.load(URLRequest(url: url))
        refreshState()
    }

    func reportInvalidAddress() {
        failure = .invalidAddress
    }

    func loadStoredAddressIfNeeded(_ value: String?) {
        guard webView.url == nil, let value, let url = URL(string: value) else { return }
        load(url)
    }

    func goBack() {
        guard webView.canGoBack else { return }
        webView.goBack()
    }

    func goForward() {
        guard webView.canGoForward else { return }
        webView.goForward()
    }

    func reloadOrStop() {
        if webView.isLoading {
            webView.stopLoading()
            isLoading = false
        } else if webView.url != nil {
            webView.reload()
        }
    }

    func retry() {
        failure = nil
        if webView.url != nil {
            webView.reload()
        } else if let currentURLString, let url = URL(string: currentURLString) {
            load(url)
        }
    }

    func clear() {
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
        currentURLString = nil
        pageTitle = nil
        isLoading = false
        canGoBack = false
        canGoForward = false
        failure = nil
    }

    private func refreshState() {
        if let url = webView.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            currentURLString = url.absoluteString
        }
        pageTitle = webView.title
        isLoading = webView.isLoading
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
    }

    private func mapFailure(_ error: Error) -> WebLoadFailure? {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
            return nil
        }

        switch URLError.Code(rawValue: nsError.code) {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            return .offline
        case .badURL, .unsupportedURL:
            return .invalidAddress
        case .secureConnectionFailed, .serverCertificateHasBadDate,
             .serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
             .serverCertificateNotYetValid, .clientCertificateRejected:
            return .secureConnectionFailed
        default:
            return .unavailable
        }
    }
}

extension WebViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        failure = nil
        refreshState()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        refreshState()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        refreshState()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failure = mapFailure(error)
        refreshState()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failure = mapFailure(error)
        refreshState()
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }
}

@MainActor
final class PaneRuntimeStore: ObservableObject {
    private var webControllers: [UUID: WebViewController] = [:]

    func webController(for paneID: UUID) -> WebViewController {
        if let existing = webControllers[paneID] {
            return existing
        }
        let controller = WebViewController()
        webControllers[paneID] = controller
        return controller
    }
}
