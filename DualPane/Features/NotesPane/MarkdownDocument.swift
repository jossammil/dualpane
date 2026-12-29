import Foundation

/// A note split into the blocks its preview shows.
struct MarkdownDocument: Equatable, Sendable {
    struct Block: Identifiable, Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case paragraph
            case heading(level: Int)
            case code
            case rule
            case table(rows: [[AttributedString]])
        }

        enum Marker: Equatable, Sendable {
            case bullet
            case number(Int)
            case task(isDone: Bool)
        }

        let id: Int
        var kind: Kind
        var text: AttributedString
        var quoteDepth = 0
        var listDepth = 0
        /// Only on the first block of a list item.
        var marker: Marker?
    }

    private(set) var blocks: [Block] = []

    init(_ markdown: String) {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .full,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        let source = Self.withoutProperties(markdown)
        guard let parsed = try? AttributedString(markdown: source, options: options) else {
            blocks = [Block(id: 0, kind: .paragraph, text: AttributedString(source))]
            return
        }

        var markedListItems: Set<Int> = []
        for (intent, range) in parsed.runs[\.presentationIntent] {
            append(AttributedString(parsed[range]), intent: intent, markedListItems: &markedListItems)
        }
        for index in blocks.indices { finish(&blocks[index]) }
    }

    private mutating func append(
        _ text: AttributedString,
        intent: PresentationIntent?,
        markedListItems: inout Set<Int>
    ) {
        let components = intent?.components ?? []
        if appendTableCell(text, components: components) { return }

        // The innermost component says what the block is; the ones around it are lists and quotes.
        var block = Block(id: blocks.count, kind: .paragraph, text: text)
        switch components.first?.kind {
        case .header(let level): block.kind = .heading(level: level)
        case .codeBlock: block.kind = .code
        case .thematicBreak: block.kind = .rule
        default: break
        }

        for (index, component) in components.enumerated() {
            switch component.kind {
            case .blockQuote:
                block.quoteDepth += 1
            case .orderedList, .unorderedList:
                block.listDepth += 1
            case .listItem(let ordinal) where block.marker == nil && block.listDepth == 0:
                guard markedListItems.insert(component.identity).inserted else { continue }
                let list = components.dropFirst(index + 1).first
                block.marker = list?.kind == .orderedList ? .number(ordinal) : .bullet
            default:
                break
            }
        }
        blocks.append(block)
    }

    /// Cells arrive one by one, and empty ones not at all, so they're placed by row and column.
    private mutating func appendTableCell(_ text: AttributedString, components: [PresentationIntent.IntentType]) -> Bool {
        var column: Int?
        var row: Int?
        var table: (identity: Int, columnCount: Int)?
        for component in components {
            switch component.kind {
            case .tableCell(let index): column = index
            case .tableHeaderRow: row = 0
            case .tableRow(let index): row = index
            case .table(let columns): table = (component.identity, columns.count)
            default: break
            }
        }
        guard let column, let row, let table else { return false }

        // Table blocks use the parser's identity, made negative so it can't match a block's index.
        let blockID = -table.identity
        if blocks.last?.id != blockID {
            blocks.append(Block(id: blockID, kind: .table(rows: []), text: AttributedString()))
        }
        guard case .table(var rows) = blocks[blocks.count - 1].kind, column < table.columnCount else { return true }
        while rows.count <= row {
            rows.append(Array(repeating: AttributedString(), count: table.columnCount))
        }
        rows[row][column] = Self.withNoteLinks(text)
        blocks[blocks.count - 1].kind = .table(rows: rows)
        return true
    }

    private func finish(_ block: inout Block) {
        switch block.kind {
        case .rule, .table:
            return
        case .code:
            while block.text.characters.last == "\n" { block.text.characters.removeLast() }
        case .paragraph, .heading:
            if block.marker == .bullet, let isDone = Self.takeTaskMarker(from: &block.text) {
                block.marker = .task(isDone: isDone)
            }
            block.text = Self.withNoteLinks(Self.withLineBreaks(block.text))
        }
    }

    // MARK: Obsidian's Markdown

    /// Leaves out the properties Obsidian keeps between `---` lines at the top of a note.
    static func withoutProperties(_ markdown: String) -> String {
        let lines = markdown.split(separator: "\n", omittingEmptySubsequences: false)
        func isFence(_ line: Substring) -> Bool { line.trimmingCharacters(in: .whitespaces) == "---" }
        guard let first = lines.first, isFence(first),
              let end = lines.dropFirst().firstIndex(where: isFence) else { return markdown }
        return lines[(end + 1)...].joined(separator: "\n")
    }

    /// Obsidian shows a single line break as one, while standard Markdown joins the lines.
    private static func withLineBreaks(_ text: AttributedString) -> AttributedString {
        var result = text
        let softBreaks = text.runs
            .filter { $0.inlinePresentationIntent?.contains(.softBreak) == true }
            .map(\.range)
        for range in softBreaks.reversed() {
            result.replaceSubrange(range, with: AttributedString("\n"))
        }
        return result
    }

    private static func takeTaskMarker(from text: inout AttributedString) -> Bool? {
        let start = String(text.characters.prefix(4))
        let isDone: Bool
        switch start {
        case "[ ] ": isDone = false
        case "[x] ", "[X] ": isDone = true
        default: return nil
        }
        text.removeSubrange(text.startIndex..<text.characters.index(text.startIndex, offsetBy: 4))
        return isDone
    }

    private static let noteLinkScheme = "dualpane-note"

    /// Turns `[[Note]]`, `[[Note#Heading]]` and `[[Note|shown text]]` into links, except in code.
    private static func withNoteLinks(_ text: AttributedString) -> AttributedString {
        var result = text
        var searchStart = result.startIndex
        while let range = result[searchStart...].range(of: #"!?\[\[[^\[\]\n]+\]\]"#, options: .regularExpression) {
            let isCode = result[range].runs.contains { $0.inlinePresentationIntent?.contains(.code) == true }
            let inside = String(result[range].characters)
                .trimmingCharacters(in: CharacterSet(charactersIn: "![]"))
            let parts = inside.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard !isCode, let target = parts.first, let url = noteLink(to: target) else {
                searchStart = range.upperBound
                continue
            }

            var link = AttributedString(parts.last ?? target)
            link.inlinePresentationIntent = result[range].runs.first?.inlinePresentationIntent
            link.link = url
            let offset = result.characters.distance(from: result.startIndex, to: range.lowerBound) + link.characters.count
            result.replaceSubrange(range, with: link)
            searchStart = result.characters.index(result.startIndex, offsetBy: offset)
        }
        return result
    }

    private static func noteLink(to target: String) -> URL? {
        let name = target.split(separator: "#", omittingEmptySubsequences: false).first.map(String.init) ?? ""
        guard !name.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = noteLinkScheme
        components.path = name
        return components.url
    }

    /// The note a preview link points to, or nil for ordinary links.
    static func wikilinkTarget(of url: URL) -> String? {
        guard url.scheme == noteLinkScheme else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.path
    }
}

extension VaultNote {
    /// Finds the note a `[[link]]` means, the way Obsidian does: by path, or by name alone.
    static func linked(as name: String, in notes: [VaultNote]) -> VaultNote? {
        func key(_ path: String) -> String {
            let lowercased = path.lowercased().precomposedStringWithCanonicalMapping
            return lowercased.hasSuffix(".md") ? String(lowercased.dropLast(3)) : lowercased
        }
        let wanted = key(name)
        return notes
            .filter { note in
                let path = key(note.relativePath)
                return path == wanted || path.hasSuffix("/" + wanted)
            }
            .min { $0.relativePath.count < $1.relativePath.count }
    }
}
