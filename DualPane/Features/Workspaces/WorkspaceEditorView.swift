import SwiftData
import SwiftUI

struct WorkspaceEditorView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var workspace: Workspace
    let paneRuntimes: PaneRuntimeStore
    let showWorkspaces: () -> Void
    let showSettings: () -> Void

    @Environment(Updater.self) private var updater
    @State private var maximizedPaneID: UUID?
    @State private var showsRenamePrompt = false
    @State private var renameDraft = ""
    @State private var usesCompactChrome = false

    var body: some View {
        GeometryReader { proxy in
            let isLandscape = proxy.size.width > proxy.size.height
            let usesOverlayChrome = workspace.usesEdgeToEdge || (usesCompactChrome && isLandscape)
            let safeAreaInsets = proxy.safeAreaInsets

            NavigationStack {
                ZStack(alignment: .top) {
                    AdaptiveSplitView(workspace: workspace, maximizedPaneID: $maximizedPaneID) { pane, label in
                        PaneContainerView(
                            pane: pane,
                            paneLabel: label,
                            isMaximized: maximizedPaneID == pane.id,
                            usesOverlayHeader: usesOverlayChrome,
                            overlayInsets: paneHeaderInsets(
                                for: pane,
                                isLandscape: isLandscape,
                                safeAreaInsets: safeAreaInsets
                            ),
                            paneRuntimes: paneRuntimes,
                            toggleMaximize: { toggleMaximize(pane.id) }
                        )
                    }

                    if usesOverlayChrome {
                        compactWorkspaceBar(isLandscape: isLandscape, safeAreaInsets: safeAreaInsets)
                            .zIndex(10)
                    }
                }
                .ignoresSafeArea(
                    .container,
                    edges: workspace.usesEdgeToEdge ? .all : []
                )
                .navigationTitle(workspace.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { workspaceToolbar(isLandscape: isLandscape) }
                .toolbar(usesOverlayChrome ? .hidden : .visible, for: .navigationBar)
            }
            .onChange(of: isLandscape) { _, isNowLandscape in
                if !isNowLandscape {
                    usesCompactChrome = false
                }
            }
        }
        .onAppear {
            workspace.markOpened()
            try? modelContext.save()
        }
        .alert("Rename Workspace", isPresented: $showsRenamePrompt) {
            TextField("Workspace name", text: $renameDraft)
            Button("Cancel", role: .cancel) {}
            Button("Save") { commitRename() }
                .disabled(renameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("Choose a short name for this pair of panes.")
        }
    }

    @ToolbarContentBuilder
    private func workspaceToolbar(isLandscape: Bool) -> some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(action: showWorkspaces) {
                Label("Workspaces", systemImage: "square.stack")
            }
            .updateDot(updater.availableBuild != nil)
        }

        ToolbarItemGroup(placement: .topBarTrailing) {
            if maximizedPaneID != nil {
                Button {
                    maximizedPaneID = nil
                } label: {
                    Label("Restore split", systemImage: "rectangle.split.2x1")
                }
            }

            Menu {
                workspaceMenuItems(isLandscape: isLandscape, offersFullScreen: isLandscape && !workspace.usesEdgeToEdge)
            } label: {
                Label("Workspace actions", systemImage: "ellipsis.circle")
            }
        }
    }

    private func compactWorkspaceBar(isLandscape: Bool, safeAreaInsets: EdgeInsets) -> some View {
        HStack(spacing: 2) {
            Button(action: showWorkspaces) {
                Image(systemName: "square.stack")
                    .frame(width: 28, height: 28)
            }
            .updateDot(updater.availableBuild != nil)
            .accessibilityLabel("Workspaces")

            Text(workspace.name)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)

            Spacer(minLength: 4)

            if maximizedPaneID != nil {
                Button {
                    maximizedPaneID = nil
                } label: {
                    Image(systemName: "rectangle.split.2x1")
                        .frame(width: 28, height: 28)
                }
                .accessibilityLabel("Restore split")
            }

            Menu {
                workspaceMenuItems(isLandscape: isLandscape, offersFullScreen: false)
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 28, height: 28)
            }
            .accessibilityLabel("Compact workspace actions")

            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    workspace.usesEdgeToEdge = false
                    usesCompactChrome = false
                    workspace.updatedAt = .now
                    try? modelContext.save()
                }
            } label: {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
                    .frame(width: 28, height: 28)
            }
            .accessibilityLabel(workspace.usesEdgeToEdge ? "Exit edge to edge" : "Exit full screen")
        }
        .font(.caption)
        .buttonStyle(.plain)
        .padding(.leading, (workspace.usesEdgeToEdge ? safeAreaInsets.leading : 0) + 4)
        .padding(.trailing, (workspace.usesEdgeToEdge ? safeAreaInsets.trailing : 0) + 4)
        .frame(height: 28)
        .background(.ultraThinMaterial)
        .overlay(alignment: .bottom) { Divider() }
        .padding(.top, workspace.usesEdgeToEdge ? safeAreaInsets.top : 0)
        .accessibilityIdentifier("Compact workspace bar")
    }

    @ViewBuilder
    private func workspaceMenuItems(isLandscape: Bool, offersFullScreen: Bool) -> some View {
        Button(action: beginRename) {
            Label("Rename Workspace", systemImage: "pencil")
        }
        Button(action: swapPanes) {
            Label("Swap Panes", systemImage: isLandscape ? "arrow.left.arrow.right" : "arrow.up.arrow.down")
        }
        Button {
            workspace.splitFraction = 0.5
            workspace.updatedAt = .now
        } label: {
            Label("Equal Split", systemImage: "equal")
        }

        Divider()
        Toggle(isOn: edgeToEdgeBinding) {
            Label("Edge to Edge", systemImage: "arrow.up.left.and.arrow.down.right")
        }
        if offersFullScreen {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    usesCompactChrome = true
                }
            } label: {
                Label("Full Screen", systemImage: "rectangle.expand.vertical")
            }
        }

        Divider()
        Button(action: showSettings) {
            Label("Settings", systemImage: "gearshape")
        }
    }

    private var edgeToEdgeBinding: Binding<Bool> {
        Binding(
            get: { workspace.usesEdgeToEdge },
            set: { isEnabled in
                withAnimation(.easeInOut(duration: 0.18)) {
                    workspace.usesEdgeToEdge = isEnabled
                    if !isEnabled {
                        usesCompactChrome = false
                    }
                }
                workspace.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func paneHeaderInsets(
        for pane: PaneState,
        isLandscape: Bool,
        safeAreaInsets: EdgeInsets
    ) -> EdgeInsets {
        guard workspace.usesEdgeToEdge else {
            return EdgeInsets(top: 28, leading: 0, bottom: 0, trailing: 0)
        }

        let paneTouchesTop = maximizedPaneID != nil || isLandscape || pane.id == workspace.paneA.id
        let paneTouchesLeading = maximizedPaneID != nil || !isLandscape || pane.id == workspace.paneA.id
        let paneTouchesTrailing = maximizedPaneID != nil || !isLandscape || pane.id == workspace.paneB.id

        return EdgeInsets(
            top: paneTouchesTop ? safeAreaInsets.top + 28 : 0,
            leading: paneTouchesLeading ? safeAreaInsets.leading : 0,
            bottom: 0,
            trailing: paneTouchesTrailing ? safeAreaInsets.trailing : 0
        )
    }

    private func beginRename() {
        renameDraft = workspace.name
        showsRenamePrompt = true
    }

    private func commitRename() {
        let trimmedName = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        workspace.name = trimmedName
        workspace.updatedAt = .now
        try? modelContext.save()
    }

    private func toggleMaximize(_ paneID: UUID) {
        maximizedPaneID = maximizedPaneID == paneID ? nil : paneID
    }

    private func swapPanes() {
        let originalPaneA = workspace.paneA
        workspace.paneA = workspace.paneB
        workspace.paneB = originalPaneA
        workspace.updatedAt = .now
        try? modelContext.save()
    }
}

private extension View {
    /// Marks a button when a newer DualPane is ready to install.
    func updateDot(_ isVisible: Bool) -> some View {
        overlay(alignment: .topTrailing) {
            if isVisible {
                Circle()
                    .fill(.red)
                    .frame(width: 7, height: 7)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityValue(isVisible ? "Update available" : "")
    }
}
