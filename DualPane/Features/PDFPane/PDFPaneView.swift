import SwiftUI
import UniformTypeIdentifiers

struct PDFPaneView: View {
    @Environment(WorkspaceSession.self) private var session
    @Bindable var pane: PaneState

    @State private var loader = PDFLoader()
    @State private var viewProxy = PDFViewProxy()
    @State private var showsFileImporter = false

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
        .task(id: PDFSource(pane)) {
            if let renewed = await loader.load(PDFSource(pane)) { pane.pdfBookmarkData = renewed }
        }
        .onDisappear { loader.release() }
    }

    private var pdfToolbar: some View {
        HStack {
            Button {
                showsFileImporter = true
            } label: {
                Label(loader.document == nil ? "Choose PDF" : "Replace", systemImage: "folder")
                    .frame(minHeight: 32)
            }

            Spacer()

            if loader.document != nil {
                Button(action: viewProxy.find) {
                    Label("Find in PDF", systemImage: "magnifyingglass")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 32, minHeight: 32)
                }
            }

            if pane.pdfLastKnownFilename != nil {
                Menu {
                    if loader.document != nil, pane.pdfStoredFileName == nil {
                        Button(action: keepCopy) {
                            Label("Keep a Copy in DualPane", systemImage: "square.and.arrow.down")
                        }
                    }
                    if let url = loader.fileURL {
                        ShareLink(item: url)
                    }
                    Button(role: .destructive, action: pane.closePDF) {
                        Label("Close PDF", systemImage: "xmark")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(minWidth: 32, minHeight: 32)
                }
                .accessibilityLabel("PDF actions")
            }
        }
        .font(.caption)
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 2)
        .background(Color(uiColor: .tertiarySystemBackground))
    }

    @ViewBuilder
    private var content: some View {
        if let document = loader.document {
            PDFKitView(
                document: document,
                proxy: viewProxy,
                lastPageIndex: $pane.pdfLastPageIndex,
                capture: capture
            )
            .accessibilityLabel(pane.pdfLastKnownFilename ?? "PDF document")
        } else if let error = loader.error {
            ContentUnavailableView {
                Label(
                    error == .nothingChosen ? "No PDF Selected" : "PDF Unavailable",
                    systemImage: error == .nothingChosen ? "doc.richtext" : "exclamationmark.triangle"
                )
            } description: {
                Text(error.localizedDescription)
            } actions: {
                Button(error == .nothingChosen ? "Choose PDF" : "Locate PDF") {
                    showsFileImporter = true
                }
                .buttonStyle(.borderedProminent)
            }
        } else {
            ProgressView("Opening PDF…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            pane.showPDF(bookmarkData: try PDFLoader.bookmark(for: url), storedFileName: nil, name: url.lastPathComponent)
        } catch {
            session.show("Permission for that file couldn’t be saved. Choose the PDF again.")
        }
    }

    /// Useful when the original may move, or when its file provider doesn't keep permissions.
    private func keepCopy() {
        guard let url = loader.fileURL else { return }
        Task {
            do {
                let name = try await Task.detached { try StoredFiles.shared.add(copying: url) }.value
                pane.showPDF(bookmarkData: nil, storedFileName: name, name: pane.pdfLastKnownFilename ?? name)
                session.show("DualPane now has its own copy.")
            } catch {
                session.show("The copy could not be saved. \(error.localizedDescription)")
            }
        }
    }

    private func capture(text: String, pages: String?, withComment: Bool) {
        let source = Capture.Source.pdf(fileName: pane.pdfLastKnownFilename ?? "PDF", pages: pages)
        session.capture(Capture(text: text, source: source), from: pane, withComment: withComment)
    }
}
