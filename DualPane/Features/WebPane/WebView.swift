import SwiftUI
import WebKit

struct WebView: UIViewRepresentable {
    let controller: WebViewController

    func makeUIView(context: Context) -> WKWebView {
        controller.webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}
}
