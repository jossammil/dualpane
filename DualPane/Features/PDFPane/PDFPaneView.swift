import SwiftUI
import UniformTypeIdentifiers

struct PDFPaneView: View {
    @Bindable var pane: PaneState
    @StateObject private var loader = SecurityScopedPDFLoader()
    @State private var showsFileImporter = false
    @State private var importErrorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            pdfToolbar
            Divider()
            content
        }
        .fileImporter(
            isPresented: $showsFileImporter,
            allowedContentTypes: [.pdf],
            onCompletion: handleImport
        )
        .task(id: pane.pdfBookmarkData) {
            loader.load(bookmarkData: pane.pdfBookmarkData)
        }
        .onDisappear { loader.release() }
        .alert("Could Not Open PDF", isPresented: Binding(
            get: { importErrorMessage != nil },
            set: { if !$0 { importErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importErrorMessage ?? "The selected file could not be opened.")
        }
    }

    private var pdfToolbar: some View {
        HStack {
            Button {
                showsFileImporter = true
            } label: {
                Label(pane.pdfBookmarkData == nil ? "Choose PDF" : "Replace", systemImage: "folder")
            }
            .font(.caption)

            Spacer()

            if pane.pdfBookmarkData != nil {
                Button(role: .destructive) {
                    closePDF()
                } label: {
                    Label("Close", systemImage: "xmark")
                }
                .font(.caption)
                .accessibilityLabel("Close PDF")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color(uiColor: .tertiarySystemBackground))
    }

    @ViewBuilder
    private var content: some View {
        if loader.isLoading {
            ProgressView("Opening PDF…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let document = loader.document {
            PDFKitView(document: document, lastPageIndex: $pane.pdfLastPageIndex)
                .accessibilityLabel(pane.pdfLastKnownFilename ?? "PDF document")
        } else {
            ContentUnavailableView {
                Label(
                    loader.error == .missingBookmark ? "No PDF Selected" : "PDF Unavailable",
                    systemImage: loader.error == .missingBookmark ? "doc.richtext" : "exclamationmark.triangle"
                )
            } description: {
                Text(loader.error?.errorDescription ?? "Choose a PDF from Files.")
            } actions: {
                Button(loader.error == .missingBookmark ? "Choose PDF" : "Locate PDF") {
                    showsFileImporter = true
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let bookmark = try SecurityScopedPDFLoader.bookmark(for: url)
            pane.pdfBookmarkData = bookmark
            pane.pdfLastKnownFilename = url.lastPathComponent
            pane.pdfLastPageIndex = 0
            pane.displayTitle = url.lastPathComponent
        } catch {
            importErrorMessage = "The file permission could not be saved. Please choose the PDF again."
        }
    }

    private func closePDF() {
        loader.release()
        pane.pdfBookmarkData = nil
        pane.pdfLastKnownFilename = nil
        pane.pdfLastPageIndex = nil
        pane.displayTitle = nil
        pane.contentType = .empty
    }
}
