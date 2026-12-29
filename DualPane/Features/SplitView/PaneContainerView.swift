import SwiftUI

struct PaneContainerView: View {
    @Environment(WorkspaceSession.self) private var session
    /// Which file a note uses depends on the connected vault.
    @EnvironmentObject private var vaultStore: NoteVaultStore
    @Bindable var pane: PaneState
    let paneLabel: String
    let usesOverlayHeader: Bool
    let overlayInsets: EdgeInsets

    var body: some View {
        VStack(spacing: 0) {
            paneHeader
            if !usesOverlayHeader { Divider() }
            paneBody
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(uiColor: .systemBackground))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(paneLabel)
    }

    private var paneHeader: some View {
        PaneHeaderView(
            pane: pane,
            paneLabel: paneLabel,
            isMaximized: session.maximizedPaneID == pane.id,
            isCompact: usesOverlayHeader,
            toggleMaximize: { session.toggleMaximize(pane) }
        )
        .onTapGesture(count: 2) { session.toggleMaximize(pane) }
        .padding(.top, usesOverlayHeader ? overlayInsets.top : 0)
        .padding(.leading, usesOverlayHeader ? overlayInsets.leading : 0)
        .padding(.trailing, usesOverlayHeader ? overlayInsets.trailing : 0)
    }

    @ViewBuilder
    private var paneBody: some View {
        switch pane.contentType {
        case .empty:
            EmptyPaneView(pane: pane)
        case .pdf:
            PDFPaneView(pane: pane)
        case .web:
            let controller = session.runtimes.webController(for: pane.id)
            WebPaneView(pane: pane, controller: controller)
                // A suspended page comes back as a new controller, which needs a fresh view.
                .id(ObjectIdentifier(controller))
        case .notes:
            NotesPaneView(pane: pane, editor: session.runtimes.noteEditor(for: pane))
        }
    }
}
