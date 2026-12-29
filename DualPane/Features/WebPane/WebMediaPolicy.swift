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
