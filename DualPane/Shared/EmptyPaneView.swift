import SwiftUI

struct EmptyPaneView: View {
    @Bindable var pane: PaneState

    var body: some View {
        ContentUnavailableView {
            Label("Choose Content", systemImage: "rectangle.split.2x1")
        } description: {
            Text("Open a PDF, browse a website, or write notes in this pane.")
        } actions: {
            HStack {
                contentButton(.pdf)
                contentButton(.web)
                contentButton(.notes)
            }
        }
    }

    private func contentButton(_ type: PaneContentType) -> some View {
        Button {
            pane.contentType = type
        } label: {
            Label(type.label, systemImage: type.systemImage)
        }
        .buttonStyle(.bordered)
    }
}
