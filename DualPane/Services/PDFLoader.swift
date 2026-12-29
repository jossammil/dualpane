import Foundation
import Observation
import PDFKit

enum PDFResourceError: LocalizedError, Equatable {
    case nothingChosen
    /// The pane knows which file it showed but has no permission for it, for example after a restore.
    case needsPermission(fileName: String)
    case unavailable
    case notPDF

    var errorDescription: String? {
        switch self {
        case .nothingChosen:
            "Choose a PDF to display in this pane."
        case .needsPermission(let fileName):
            "Choose “\(fileName)” again to open it here."
        case .unavailable:
            "The PDF was moved or deleted, or it couldn’t be downloaded from iCloud or its file provider."
        case .notPDF:
            "The selected file could not be opened as a PDF."
        }
    }
}

/// Where a pane's PDF lives.
enum PDFSource: Hashable, Sendable {
    case none
    case missingPermission(fileName: String)
    case bookmark(Data)
    case stored(fileName: String)

    @MainActor
    init(_ pane: PaneState) {
        if let name = pane.pdfStoredFileName {
            self = .stored(fileName: name)
        } else if let bookmark = pane.pdfBookmarkData {
            self = .bookmark(bookmark)
        } else if let name = pane.pdfLastKnownFilename {
            self = .missingPermission(fileName: name)
        } else {
            self = .none
        }
    }
}

/// Opens a pane's PDF off the main thread and keeps access to the file while it's shown.
@MainActor
@Observable
final class PDFLoader {
    private(set) var document: PDFDocument?
    private(set) var error: PDFResourceError?
    private(set) var isLoading = false

    @ObservationIgnored private var openFile: OpenPDF?

    /// - Returns: a renewed file permission when the saved one was out of date.
    func load(_ source: PDFSource) async -> Data? {
        release()
        isLoading = true
        let result = await Task.detached(priority: .userInitiated) {
            Result { try OpenPDF(source) }
        }.value
        // The pane moved on to another file, or went away, while this one was opening.
        guard !Task.isCancelled else { return nil }
        isLoading = false
        switch result {
        case .success(let file):
            openFile = file
            document = file.document
            return file.renewedBookmark
        case .failure(let error):
            self.error = error as? PDFResourceError ?? .unavailable
            return nil
        }
    }

    func release() {
        document = nil
        error = nil
        isLoading = false
        openFile = nil
    }

    /// The file being shown, for keeping a copy.
    var fileURL: URL? { openFile?.url }

    nonisolated static func bookmark(for url: URL) throws -> Data {
        try NoteFileService.bookmark(for: url)
    }
}

/// An open PDF. PDFKit reads pages as they're needed, so file access has to last as long as it does.
private final class OpenPDF: @unchecked Sendable {
    let document: PDFDocument
    let url: URL
    let renewedBookmark: Data?
    private let hasScopedAccess: Bool

    init(_ source: PDFSource) throws {
        var isStale = false
        switch source {
        case .none:
            throw PDFResourceError.nothingChosen
        case .missingPermission(let fileName):
            throw PDFResourceError.needsPermission(fileName: fileName)
        case .stored(let fileName):
            url = StoredFiles.shared.url(for: fileName)
        case .bookmark(let data):
            do {
                url = try URL(
                    resolvingBookmarkData: data,
                    options: [.withoutUI],
                    relativeTo: nil,
                    bookmarkDataIsStale: &isStale
                )
            } catch {
                throw PDFResourceError.unavailable
            }
        }

        let hasScopedAccess = url.startAccessingSecurityScopedResource()
        do {
            document = try Self.open(url)
        } catch {
            if hasScopedAccess { url.stopAccessingSecurityScopedResource() }
            throw error
        }
        self.hasScopedAccess = hasScopedAccess
        renewedBookmark = isStale ? try? url.bookmarkData() : nil
    }

    /// A coordinated read makes iCloud and other providers download the file first.
    private static func open(_ url: URL) throws -> PDFDocument {
        var coordinationError: NSError?
        var result: Result<PDFDocument, Error> = .failure(PDFResourceError.unavailable)
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
            guard FileManager.default.isReadableFile(atPath: url.path) else { return }
            result = PDFDocument(url: url).map(Result.success) ?? .failure(PDFResourceError.notPDF)
        }
        return try result.get()
    }

    deinit {
        if hasScopedAccess { url.stopAccessingSecurityScopedResource() }
    }
}
