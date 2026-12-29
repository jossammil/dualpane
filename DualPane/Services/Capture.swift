import Foundation

/// A passage selected in a web page or PDF, ready to be added to a note.
struct Capture: Equatable, Sendable {
    enum Source: Equatable, Sendable {
        case web(title: String?, url: URL?)
        case pdf(fileName: String, pages: String?)
    }

    var text: String
    var source: Source
    var date: Date = .now
    var comment = ""

    /// The Markdown added to the note: a quote, where it came from and when, and the comment.
    var markdown: String {
        let quote = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines)
            .map { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                return trimmed.isEmpty ? ">" : "> \(trimmed)"
            }
            .joined(separator: "\n")
        let day = date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        let trimmedComment = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        return [quote, "Source: \(sourceDescription) · \(day)", trimmedComment]
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }

    private var sourceDescription: String {
        switch source {
        case .web(let title, let url):
            guard let url else { return title ?? "Web page" }
            let name = title.flatMap { $0.isEmpty ? nil : $0 } ?? url.host(percentEncoded: false) ?? url.absoluteString
            return "[\(Self.escapedLinkText(name))](\(Self.escapedLinkTarget(url)))"
        case .pdf(let fileName, let pages):
            return pages.map { "\(fileName), \($0)" } ?? fileName
        }
    }

    private static func escapedLinkText(_ text: String) -> String {
        text.components(separatedBy: .newlines).joined(separator: " ")
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "[", with: "\\[")
            .replacingOccurrences(of: "]", with: "\\]")
    }

    private static func escapedLinkTarget(_ url: URL) -> String {
        url.absoluteString
            .replacingOccurrences(of: "(", with: "%28")
            .replacingOccurrences(of: ")", with: "%29")
            .replacingOccurrences(of: " ", with: "%20")
    }
}
