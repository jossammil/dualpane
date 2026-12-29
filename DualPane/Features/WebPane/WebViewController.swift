import Combine
import Foundation
import Observation
import UIKit
import WebKit

/// What a web pane asks the rest of the workspace to do.
@MainActor
struct WebPaneActions {
    var openInOtherPane: (URL) -> Void = { _ in }
    var downloadFinished: (_ storedFileName: String) -> Void = { _ in }
    var downloadFailed: (_ message: String) -> Void = { _ in }
    var capture: (_ capture: Capture, _ withComment: Bool) -> Void = { _, _ in }
}

@MainActor
@Observable
final class WebViewController: NSObject {
    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored var actions = WebPaneActions()

    private(set) var currentURLString: String?
    private(set) var pageTitle: String?
    private(set) var isLoading = false
    private(set) var loadProgress = 0.0
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var isSecure = false
    private(set) var isShowingPDF = false
    private(set) var failure: WebLoadFailure?

    @ObservationIgnored private var prefersDesktopSite = false
    @ObservationIgnored private var failedURL: URL?
    @ObservationIgnored private var hasContent: Bool
    @ObservationIgnored private var recentCrashes: [Date] = []
    @ObservationIgnored private var selectedText = ""
    @ObservationIgnored private var downloadNames: [ObjectIdentifier: (file: URL, name: String)] = [:]
    @ObservationIgnored private var observations: Set<AnyCancellable> = []

    /// - Parameter suspendedState: a page's earlier `interactionState`, to reopen it with its history.
    init(restoring suspendedState: Any? = nil) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        WebMediaPolicy.apply(to: configuration)
        let webView = PaneWebView(frame: .zero, configuration: configuration)
        self.webView = webView
        hasContent = suspendedState != nil
        super.init()

        SelectionReporter.install(in: configuration.userContentController) { [weak self] in self?.selectedText = $0 }
        webView.addToNote = { [weak self] withComment in self?.captureSelection(withComment: withComment) }
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isFindInteractionEnabled = true
        observeWebView()
        if let suspendedState { webView.interactionState = suspendedState }
    }

    var isOnScreen: Bool { webView.window != nil }

    private func observeWebView() {
        webView.publisher(for: \.url)
            .sink { [weak self] url in
                guard let self, WebNavigationPolicy.isWebAddress(url) else { return }
                update(\.currentURLString, to: url?.absoluteString)
            }
            .store(in: &observations)
        webView.publisher(for: \.title).sink { [weak self] in self?.update(\.pageTitle, to: $0) }.store(in: &observations)
        webView.publisher(for: \.isLoading).sink { [weak self] in self?.update(\.isLoading, to: $0) }.store(in: &observations)
        webView.publisher(for: \.canGoBack).sink { [weak self] in self?.update(\.canGoBack, to: $0) }.store(in: &observations)
        webView.publisher(for: \.canGoForward).sink { [weak self] in self?.update(\.canGoForward, to: $0) }.store(in: &observations)
        webView.publisher(for: \.hasOnlySecureContent).sink { [weak self] in self?.update(\.isSecure, to: $0) }.store(in: &observations)
        webView.publisher(for: \.estimatedProgress).sink { [weak self] in self?.update(\.loadProgress, to: $0) }.store(in: &observations)
    }

    private func update<Value: Equatable>(_ property: ReferenceWritableKeyPath<WebViewController, Value>, to value: Value) {
        if self[keyPath: property] != value { self[keyPath: property] = value }
    }

    // MARK: Browsing

    func load(_ url: URL) {
        guard WebNavigationPolicy.isWebAddress(url) else {
            reportInvalidAddress()
            return
        }
        hasContent = true
        failure = nil
        failedURL = nil
        currentURLString = url.absoluteString
        webView.load(URLRequest(url: url))
    }

    func reportInvalidAddress() {
        failure = .invalidAddress
        failedURL = nil
    }

    func loadStoredAddressIfNeeded(_ value: String?) {
        guard !hasContent, let value, let url = URL(string: value) else { return }
        load(url)
    }

    func goBack() {
        dismissFailure()
        webView.goBack()
    }

    func goForward() {
        dismissFailure()
        webView.goForward()
    }

    func reloadOrStop() {
        if webView.isLoading {
            webView.stopLoading()
        } else {
            retry()
        }
    }

    /// Loads the address that failed, not the last page that worked.
    func retry() {
        recentCrashes = []
        if let failedURL {
            load(failedURL)
        } else if webView.url != nil {
            failure = nil
            webView.reload()
        } else if let currentURLString, let url = URL(string: currentURLString) {
            load(url)
        } else {
            failure = nil
        }
    }

    private func dismissFailure() {
        failure = nil
        failedURL = nil
    }

    func stop() {
        webView.stopLoading()
        webView.pauseAllMediaPlayback()
    }

    func setPrefersDesktopSite(_ isOn: Bool) {
        guard prefersDesktopSite != isOn else { return }
        prefersDesktopSite = isOn
        if webView.url != nil { webView.reload() }
    }

    func findInPage() {
        webView.findInteraction?.presentFindNavigator(showingReplace: false)
    }

    // MARK: Files

    /// Saves the PDF on screen, so it can be opened in a PDF pane.
    func downloadCurrentPage() {
        guard let url = webView.url else { return }
        Task {
            let download = await webView.startDownload(using: URLRequest(url: url))
            download.delegate = self
        }
    }

    // MARK: Selected text

    private func captureSelection(withComment: Bool) {
        Task {
            let inMainFrame = try? await webView.callAsyncJavaScript(
                "return String(window.getSelection() ?? '')",
                contentWorld: .defaultClient
            ) as? String
            // A selection inside an embedded frame is only known from what the frame reported.
            let text = [inMainFrame, selectedText]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
            guard let text else { return }
            actions.capture(Capture(text: text, source: .web(title: webView.title, url: webView.url)), withComment)
        }
    }
}

// MARK: - Navigation

extension WebViewController: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        preferences: WKWebpagePreferences,
        decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
    ) {
        preferences.preferredContentMode = prefersDesktopSite ? .desktop : .recommended
        if navigationAction.shouldPerformDownload {
            decisionHandler(.download, preferences)
            return
        }
        let url = navigationAction.request.url
        switch WebNavigationPolicy.decide(for: url, isUserTap: navigationAction.navigationType == .linkActivated) {
        case .load:
            decisionHandler(.allow, preferences)
        case .openOutside:
            decisionHandler(.cancel, preferences)
            if let url { UIApplication.shared.open(url) }
        case .ignore:
            decisionHandler(.cancel, preferences)
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        let response = navigationResponse.response
        let isAttachment = (response as? HTTPURLResponse)?
            .value(forHTTPHeaderField: "Content-Disposition")?
            .lowercased().hasPrefix("attachment") ?? false
        if isAttachment || !navigationResponse.canShowMIMEType {
            decisionHandler(.download)
            return
        }
        if navigationResponse.isForMainFrame {
            update(\.isShowingPDF, to: response.mimeType == "application/pdf")
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        dismissFailure()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        selectedText = ""
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    private func report(_ error: Error) {
        guard let failure = WebNavigationPolicy.failure(for: error) else { return }
        let url = (error as NSError).userInfo[NSURLErrorFailingURLErrorKey] as? URL
        failedURL = url
        if let url, WebNavigationPolicy.isWebAddress(url) { currentURLString = url.absoluteString }
        self.failure = failure
    }

    /// iOS closes a page's process when memory is short. Reload it, unless it keeps happening.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        recentCrashes = recentCrashes.filter { $0.timeIntervalSinceNow > -60 } + [.now]
        if recentCrashes.count > 2 {
            failure = .stoppedResponding
        } else {
            webView.reload()
        }
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }
}

// MARK: - Downloads

extension WebViewController: WKDownloadDelegate {
    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        // Download outside the Downloads folder first, so a partial file never shows up there.
        let file = FileManager.default.temporaryDirectory.appending(path: "download-\(UUID().uuidString)")
        downloadNames[ObjectIdentifier(download)] = (file, suggestedFilename)
        completionHandler(file)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let (file, name) = downloadNames.removeValue(forKey: ObjectIdentifier(download)) else { return }
        do {
            actions.downloadFinished(try StoredFiles.shared.add(movingFrom: file, name: name))
        } catch {
            actions.downloadFailed("“\(name)” could not be saved. \(error.localizedDescription)")
        }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        let entry = downloadNames.removeValue(forKey: ObjectIdentifier(download))
        if let entry { try? FileManager.default.removeItem(at: entry.file) }
        guard (error as? URLError)?.code != .cancelled else { return }
        actions.downloadFailed("“\(entry?.name ?? "The file")” could not be downloaded. \(error.localizedDescription)")
    }
}

// MARK: - New windows, link menus and page dialogs

extension WebViewController: WKUIDelegate {
    /// Links that ask for a new window open in the same pane.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if WebNavigationPolicy.isWebAddress(navigationAction.request.url) {
            webView.load(navigationAction.request)
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        contextMenuConfigurationForElement elementInfo: WKContextMenuElementInfo,
        completionHandler: @escaping (UIContextMenuConfiguration?) -> Void
    ) {
        guard let url = elementInfo.linkURL, WebNavigationPolicy.isWebAddress(url) else {
            completionHandler(nil)
            return
        }
        completionHandler(UIContextMenuConfiguration(actionProvider: { [weak self] suggested in
            let openInOtherPane = UIAction(
                title: "Open in Other Pane",
                image: UIImage(systemName: "rectangle.split.2x1")
            ) { _ in self?.actions.openInOtherPane(url) }
            return UIMenu(children: [openInOtherPane] + suggested)
        }))
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = pageDialog(message: message, frame: frame)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        if !present(alert) { completionHandler() }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let alert = pageDialog(message: message, frame: frame)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        if !present(alert) { completionHandler(false) }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        let alert = pageDialog(message: prompt, frame: frame)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak alert] _ in
            completionHandler(alert?.textFields?.first?.text ?? "")
        })
        if !present(alert) { completionHandler(nil) }
    }

    /// Names the website, so its message can't pass for one from DualPane or iOS.
    private func pageDialog(message: String, frame: WKFrameInfo) -> UIAlertController {
        let host = frame.securityOrigin.host
        return UIAlertController(title: host.isEmpty ? "Web Page" : host, message: message, preferredStyle: .alert)
    }

    private func present(_ alert: UIAlertController) -> Bool {
        guard var presenter = webView.window?.rootViewController else { return false }
        while let presented = presenter.presentedViewController { presenter = presented }
        guard !(presenter is UIAlertController), !presenter.isBeingDismissed else { return false }
        presenter.present(alert, animated: true)
        return true
    }
}

/// A web view whose text menu offers "Add to Note".
final class PaneWebView: WKWebView {
    var addToNote: ((_ withComment: Bool) -> Void)?

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        if let addToNote { CaptureMenu.insert(into: builder, for: self, add: addToNote) }
    }
}

/// Reports selected text from every frame. It runs apart from the page's own scripts, so a page
/// can't read or fake the messages.
private final class SelectionReporter: NSObject, WKScriptMessageHandler {
    private static let name = "dualPaneSelection"
    private static let script = """
    (() => {
        let timer;
        document.addEventListener('selectionchange', () => {
            clearTimeout(timer);
            timer = setTimeout(() => {
                const text = String(window.getSelection() ?? '');
                window.webkit.messageHandlers.\(name).postMessage(text.slice(0, 100000));
            }, 150);
        });
    })();
    """

    private let report: @MainActor (String) -> Void

    private init(report: @escaping @MainActor (String) -> Void) {
        self.report = report
    }

    @MainActor
    static func install(in controller: WKUserContentController, report: @escaping @MainActor (String) -> Void) {
        controller.add(SelectionReporter(report: report), contentWorld: .defaultClient, name: name)
        controller.addUserScript(WKUserScript(
            source: script,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: false,
            in: .defaultClient
        ))
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if let text = message.body as? String { report(text) }
    }
}
