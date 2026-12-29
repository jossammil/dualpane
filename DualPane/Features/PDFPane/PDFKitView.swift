import PDFKit
import SwiftUI

struct PDFKitView: UIViewRepresentable {
    let document: PDFDocument
    @Binding var lastPageIndex: Int?

    func makeCoordinator() -> Coordinator {
        Coordinator(lastPageIndex: $lastPageIndex)
    }

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.autoScales = true
        pdfView.minScaleFactor = pdfView.scaleFactorForSizeToFit
        pdfView.maxScaleFactor = 5
        pdfView.document = document
        context.coordinator.observe(pdfView)
        restorePage(in: pdfView)
        return pdfView
    }

    func updateUIView(_ pdfView: PDFView, context: Context) {
        if pdfView.document !== document {
            pdfView.document = document
            restorePage(in: pdfView)
        }
    }

    static func dismantleUIView(_ pdfView: PDFView, coordinator: Coordinator) {
        coordinator.stopObserving()
        pdfView.document = nil
    }

    private func restorePage(in pdfView: PDFView) {
        guard
            let lastPageIndex,
            lastPageIndex >= 0,
            lastPageIndex < document.pageCount,
            let page = document.page(at: lastPageIndex)
        else { return }
        pdfView.go(to: page)
    }

    final class Coordinator {
        private var lastPageIndex: Binding<Int?>
        private var observer: NSObjectProtocol?
        private weak var pdfView: PDFView?

        init(lastPageIndex: Binding<Int?>) {
            self.lastPageIndex = lastPageIndex
        }

        func observe(_ pdfView: PDFView) {
            self.pdfView = pdfView
            observer = NotificationCenter.default.addObserver(
                forName: .PDFViewPageChanged,
                object: pdfView,
                queue: .main
            ) { [weak self] _ in
                guard
                    let self,
                    let document = pdfView.document,
                    let currentPage = pdfView.currentPage
                else { return }
                self.lastPageIndex.wrappedValue = document.index(for: currentPage)
            }
        }

        func stopObserving() {
            if let observer {
                NotificationCenter.default.removeObserver(observer)
            }
            observer = nil
            pdfView = nil
        }

        deinit { stopObserving() }
    }
}
