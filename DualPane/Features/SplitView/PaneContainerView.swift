import SwiftUI

struct PaneContainerView: View {
    @Bindable var pane: PaneState
    let paneLabel: String
    let isMaximized: Bool
    let usesOverlayHeader: Bool
    let overlayInsets: EdgeInsets
    let paneRuntimes: PaneRuntimeStore
    let toggleMaximize: () -> Void

    var body: some View {
        Group {
            if usesOverlayHeader {
                ZStack(alignment: .top) {
                    Color(uiColor: .systemBackground)

                    paneBody
                        .padding(.top, overlayInsets.top + 28)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    paneHeader(isCompact: true)
                        .padding(.top, overlayInsets.top)
                        .padding(.leading, overlayInsets.leading)
                        .padding(.trailing, overlayInsets.trailing)
                        .zIndex(2)
                }
            } else {
                VStack(spacing: 0) {
                    paneHeader(isCompact: false)
                    Divider()
                    paneBody
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .background(Color(uiColor: .systemBackground))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(paneLabel)
    }

    private func paneHeader(isCompact: Bool) -> some View {
        PaneHeaderView(
            pane: pane,
            paneLabel: paneLabel,
            isMaximized: isMaximized,
            isCompact: isCompact,
            toggleMaximize: toggleMaximize
        )
        .onTapGesture(count: 2, perform: toggleMaximize)
    }

    @ViewBuilder
    private var paneBody: some View {
        switch pane.contentType {
        case .empty:
            EmptyPaneView(pane: pane)
        case .pdf:
            PDFPaneView(pane: pane)
        case .web:
            WebPaneView(pane: pane, controller: paneRuntimes.webController(for: pane.id))
        case .notes:
            NotesPaneView(pane: pane)
        }
    }
}
