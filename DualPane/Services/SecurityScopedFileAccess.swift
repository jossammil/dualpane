import Combine
import Foundation
import PDFKit

enum PDFResourceError: LocalizedError, Equatable {
    case missingBookmark
    case staleBookmark
    case unavailable
    case notPDF

    var errorDescription: String? {
        switch self {
        case .missingBookmark:
            "Choose a PDF to display in this pane."
        case .staleBookmark:
            "This saved file permission is out of date. Locate the PDF again."
        case .unavailable:
            "The PDF is missing, offline, or no longer available from its file provider."
        case .notPDF:
            "The selected file could not be opened as a PDF."
        }
    }
}

@MainActor
final class SecurityScopedPDFLoader: ObservableObject {
    @Published private(set) var document: PDFDocument?
    @Published private(set) var error: PDFResourceError?
    @Published private(set) var isLoading = false

    private var accessedURL: URL?
    private var startedSecurityScope = false

    func load(bookmarkData: Data?) {
        release()
        guard let bookmarkData else {
            error = .missingBookmark
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            var isStale = false
            let url = try URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )

            guard !isStale else {
                error = .staleBookmark
                return
            }

            let started = url.startAccessingSecurityScopedResource()
            accessedURL = url
            startedSecurityScope = started

            guard FileManager.default.fileExists(atPath: url.path) else {
                error = .unavailable
                stopAccessingResource()
                return
            }

            guard let document = PDFDocument(url: url) else {
                error = .notPDF
                stopAccessingResource()
                return
            }

            self.document = document
            error = nil
        } catch {
            self.error = .unavailable
            stopAccessingResource()
        }
    }

    func release() {
        document = nil
        error = nil
        isLoading = false
        stopAccessingResource()
    }

    static func bookmark(for url: URL) throws -> Data {
        let started = url.startAccessingSecurityScopedResource()
        defer {
            if started {
                url.stopAccessingSecurityScopedResource()
            }
        }

        return try url.bookmarkData(
            options: [],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
    }

    private func stopAccessingResource() {
        if startedSecurityScope, let accessedURL {
            accessedURL.stopAccessingSecurityScopedResource()
        }
        accessedURL = nil
        startedSecurityScope = false
    }

    deinit {
        if startedSecurityScope, let accessedURL {
            accessedURL.stopAccessingSecurityScopedResource()
        }
    }
}
