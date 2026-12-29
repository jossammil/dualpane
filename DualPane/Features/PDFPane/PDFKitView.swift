import PDFKit
import SwiftUI

/// Lets the pane's menu reach the PDF view, for Find.
@MainActor
final class PDFViewProxy {
    fileprivate weak var view: PanePDFView?

    func find() {
        view?.findInteraction.presentFindNavigator(showingReplace: false)
    }
}

struct PDFKitView: UIViewRepresentable {
    let document: PDFDocument
    let proxy: PDFViewProxy
    @Binding var lastPageIndex: Int?
    let capture: (_ text: String, _ pages: String?, _ withComment: Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(lastPageIndex: $lastPageIndex)
    }

    func makeUIView(context: Context) -> PanePDFView {
        let pdfView = PanePDFView()
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.autoScales = true
        pdfView.isFindInteractionEnabled = true
        context.coordinator.observe(pdfView)
        show(document, in: pdfView)
        return pdfView
    }

    func updateUIView(_ pdfView: PanePDFView, context: Context) {
        context.coordinator.lastPageIndex = $lastPageIndex
        pdfView.capture = capture
        proxy.view = pdfView
        if pdfView.document !== document {
            show(document, in: pdfView)
        }
    }

    static func dismantleUIView(_ pdfView: PanePDFView, coordinator: Coordinator) {
        coordinator.stopObserving()
        pdfView.document = nil
    }

    private func show(_ document: PDFDocument, in pdfView: PanePDFView) {
        pdfView.pageIndexToRestore = lastPageIndex ?? 0
        pdfView.document = document
        pdfView.setNeedsLayout()
    }

    @MainActor
    final class Coordinator {
        var lastPageIndex: Binding<Int?>
        private var observer: NSObjectProtocol?

        init(lastPageIndex: Binding<Int?>) {
            self.lastPageIndex = lastPageIndex
        }

        func observe(_ pdfView: PanePDFView) {
            observer = NotificationCenter.default.addObserver(
                forName: .PDFViewPageChanged,
                object: pdfView,
                queue: .main
            ) { [weak self, weak pdfView] _ in
                MainActor.assumeIsolated {
                    // PDFKit reports page 1 while it lays out, before the saved page is back.
                    guard let self, let pdfView, pdfView.pageIndexToRestore == nil,
                          let index = pdfView.currentPageIndex,
                          self.lastPageIndex.wrappedValue != index else { return }
                    self.lastPageIndex.wrappedValue = index
                }
            }
        }

        func stopObserving() {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
        }
    }
}

/// A PDF view that fits its pane, reopens at the saved page and offers "Add to Note".
final class PanePDFView: PDFView {
    var pageIndexToRestore: Int?
    var capture: ((_ text: String, _ pages: String?, _ withComment: Bool) -> Void)?
    private var laidOutWidth: CGFloat = 0

    var currentPageIndex: Int? {
        guard let document, let currentPage else { return nil }
        let index = document.index(for: currentPage)
        return index == NSNotFound ? nil : index
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard document != nil, bounds.width > 0, bounds.height > 0 else { return }

        // The smallest zoom fits the page to the pane, so it changes with the pane's width.
        if bounds.width != laidOutWidth || pageIndexToRestore != nil {
            laidOutWidth = bounds.width
            let fit = scaleFactorForSizeToFit
            if fit > 0 {
                let wasFitted = autoScales
                minScaleFactor = fit
                maxScaleFactor = max(5, fit * 5)
                if wasFitted || scaleFactor < fit {
                    scaleFactor = fit
                    autoScales = true
                }
            }
        }

        if let index = pageIndexToRestore {
            // Wait for PDFKit to finish this layout pass, or the jump is ignored.
            DispatchQueue.main.async { [weak self] in
                guard let self, pageIndexToRestore == index else { return }
                if index > 0, let page = document?.page(at: index) { go(to: page) }
                pageIndexToRestore = nil
            }
        }
    }

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard capture != nil else { return }
        CaptureMenu.insert(into: builder, for: self) { [weak self] withComment in
            guard let self, let selection = currentSelection,
                  let text = selection.string, !text.isEmpty else { return }
            capture?(text, Self.pageDescription(for: selection), withComment)
        }
    }

    /// "page 4" or "pages 4–5", using the numbers printed in the PDF when it has them.
    static func pageDescription(for selection: PDFSelection) -> String? {
        let labels = selection.pages.compactMap { page in
            page.label ?? page.document.map { String($0.index(for: page) + 1) }
        }
        guard let first = labels.first, let last = labels.last else { return nil }
        return first == last ? "page \(first)" : "pages \(first)–\(last)"
    }
}
