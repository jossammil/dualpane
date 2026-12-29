import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let markdownNote = UTType(
        importedAs: "net.daringfireball.markdown",
        conformingTo: .plainText
    )
}

struct MarkdownNoteDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.markdownNote, .plainText] }
    static var writableContentTypes: [UTType] { [.markdownNote] }

    var text: String

    init(text: String = "") {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.text = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
