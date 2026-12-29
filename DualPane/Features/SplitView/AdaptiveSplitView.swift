import SwiftUI

struct AdaptiveSplitView<PaneContent: View>: View {
    @Bindable var workspace: Workspace
    @Binding var maximizedPaneID: UUID?
    @ViewBuilder let paneContent: (PaneState, String) -> PaneContent

    @State private var dragStartFraction: Double?
    private let dividerThickness: CGFloat = 1

    var body: some View {
        GeometryReader { proxy in
            let isLandscape = proxy.size.width > proxy.size.height

            if let maximizedPaneID {
                if workspace.paneA.id == maximizedPaneID {
                    paneContent(workspace.paneA, "Pane A")
                } else {
                    paneContent(workspace.paneB, "Pane B")
                }
            } else {
                split(size: proxy.size, isLandscape: isLandscape)
            }
        }
        .background(Color(uiColor: .systemBackground))
    }

    private func split(size: CGSize, isLandscape: Bool) -> some View {
        let available = max(0, (isLandscape ? size.width : size.height) - dividerThickness)
        let fraction = SplitFraction.clamped(workspace.splitFraction, availableLength: available)
        // Changing the layout must preserve each pane's identity and live draft.
        let layout = isLandscape
            ? AnyLayout(HStackLayout(spacing: 0))
            : AnyLayout(VStackLayout(spacing: 0))

        return layout {
            paneContent(workspace.paneA, "Pane A")
                .frame(
                    width: isLandscape ? available * fraction : nil,
                    height: isLandscape ? nil : available * fraction
                )

            DividerHandle(
                axis: isLandscape ? .horizontal : .vertical,
                onDrag: {
                    resize(with: isLandscape ? $0.width : $0.height, availableLength: available)
                },
                onEnd: { dragStartFraction = nil }
            )
            .frame(
                width: isLandscape ? dividerThickness : nil,
                height: isLandscape ? nil : dividerThickness
            )

            paneContent(workspace.paneB, "Pane B")
                .frame(
                    width: isLandscape ? available * (1 - fraction) : nil,
                    height: isLandscape ? nil : available * (1 - fraction)
                )
        }
    }

    private func resize(with translation: CGFloat, availableLength: CGFloat) {
        guard availableLength > 0 else { return }
        if dragStartFraction == nil {
            dragStartFraction = workspace.splitFraction
        }
        let proposed = (dragStartFraction ?? 0.5) + Double(translation / availableLength)
        workspace.splitFraction = SplitFraction.clamped(proposed, availableLength: availableLength)
        workspace.updatedAt = .now
    }
}

private struct DividerHandle: View {
    enum Axis {
        case vertical
        case horizontal
    }

    let axis: Axis
    let onDrag: (CGSize) -> Void
    let onEnd: () -> Void

    var body: some View {
        Rectangle()
            .fill(Color(uiColor: .separator))
            .frame(
                width: axis == .vertical ? nil : 1,
                height: axis == .vertical ? 1 : nil
            )
            .overlay {
                Color.clear
                    .frame(
                        width: axis == .vertical ? nil : 24,
                        height: axis == .vertical ? 24 : nil
                    )
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { onDrag($0.translation) }
                            .onEnded { _ in onEnd() }
                    )
            }
        .zIndex(1)
        .accessibilityElement()
        .accessibilityLabel("Pane divider")
        .accessibilityHint("Drag to resize both panes")
        .accessibilityAddTraits(.allowsDirectInteraction)
    }
}
