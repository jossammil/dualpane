import SwiftUI

/// Shows a note formatted instead of as plain Markdown.
struct MarkdownPreviewView: View {
    let text: String
    let openLink: (URL) -> OpenURLAction.Result

    @State private var document: MarkdownDocument?

    var body: some View {
        ScrollView {
            if let document {
                if document.blocks.isEmpty {
                    Text("Nothing to preview yet.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                } else {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(document.blocks, content: MarkdownBlockView.init)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .textSelection(.enabled)
        .environment(\.openURL, OpenURLAction(handler: openLink))
        .task(id: text) {
            let text = text
            document = await Task.detached(priority: .userInitiated) { MarkdownDocument(text) }.value
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Note preview")
    }
}

private struct MarkdownBlockView: View {
    let block: MarkdownDocument.Block

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let marker = block.marker {
                markerView(marker)
                    .frame(minWidth: 18, alignment: .trailing)
            }
            content
        }
        .padding(.leading, listIndent)
        .padding(.leading, CGFloat(block.quoteDepth) * 14)
        .overlay(alignment: .leading) {
            if block.quoteDepth > 0 {
                Capsule()
                    .fill(.tertiary)
                    .frame(width: 3)
            }
        }
    }

    /// Later paragraphs of a list item line up with its first one.
    private var listIndent: CGFloat {
        guard block.listDepth > 0 else { return 0 }
        return CGFloat(block.listDepth - 1) * 20 + (block.marker == nil ? 26 : 0)
    }

    @ViewBuilder
    private var content: some View {
        switch block.kind {
        case .paragraph:
            Text(block.text)
                .foregroundStyle(block.quoteDepth > 0 || block.marker == .task(isDone: true) ? .secondary : .primary)
        case .heading(let level):
            Text(block.text)
                .font(Self.headingFont(level))
                .padding(.top, level < 3 ? 6 : 2)
                .accessibilityAddTraits(.isHeader)
        case .code:
            ScrollView(.horizontal, showsIndicators: false) {
                Text(block.text)
                    .font(.callout.monospaced())
                    .padding(10)
            }
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
        case .rule:
            Divider()
        case .table(let rows):
            table(rows)
        }
    }

    @ViewBuilder
    private func markerView(_ marker: MarkdownDocument.Block.Marker) -> some View {
        switch marker {
        case .bullet:
            Text("•").accessibilityHidden(true)
        case .number(let number):
            Text("\(number).").monospacedDigit()
        case .task(let isDone):
            Image(systemName: isDone ? "checkmark.square.fill" : "square")
                .foregroundStyle(isDone ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .accessibilityLabel(isDone ? "Done" : "To do")
        }
    }

    private func table(_ rows: [[AttributedString]]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                ForEach(rows.indices, id: \.self) { row in
                    GridRow {
                        ForEach(rows[row].indices, id: \.self) { column in
                            Text(rows[row][column])
                                .fontWeight(row == 0 ? .semibold : nil)
                        }
                    }
                    if row == 0 { Divider() }
                }
            }
            .padding(10)
        }
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
    }

    private static func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: .title2.bold()
        case 2: .title3.bold()
        case 3: .headline
        default: .subheadline.bold()
        }
    }
}
