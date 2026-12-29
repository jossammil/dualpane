import SwiftUI

/// Shows both panes side by side in landscape and stacked in portrait.
///
/// The same two pane views stay alive through rotating, swapping, maximizing and resizing; only
/// their frames change. That keeps scroll positions, web pages and typing in place.
struct AdaptiveSplitView<PaneContent: View>: View {
    @Bindable var workspace: Workspace
    let isLandscape: Bool
    let maximizedPaneID: UUID?
    @ViewBuilder let paneContent: (PaneState, String) -> PaneContent

    var body: some View {
        SplitContainer(
            isLandscape: isLandscape,
            fraction: workspace.splitFraction,
            isMaximized: maximizedPaneID != nil,
            setFraction: { newFraction in
                workspace.splitFraction = newFraction
                workspace.updatedAt = .now
            }
        ) {
            ForEach([workspace.paneA, workspace.paneB]) { pane in
                let isPaneA = pane.id == workspace.paneA.id
                let isHidden = maximizedPaneID != nil && maximizedPaneID != pane.id
                paneContent(pane, isPaneA ? "Pane A" : "Pane B")
                    .opacity(isHidden ? 0 : 1)
                    .allowsHitTesting(!isHidden)
                    .accessibilityHidden(isHidden)
                    .layoutValue(key: SplitPaneLayout.IsMaximized.self, value: maximizedPaneID == pane.id)
            }
        }
        .background(Color(uiColor: .systemBackground))
    }
}

/// Holds the divider position while it's dragged. The panes are passed in ready-made, so a drag
/// only moves them and doesn't rebuild their content, and nothing is saved until it ends.
private struct SplitContainer<Panes: View>: View {
    let isLandscape: Bool
    let fraction: Double
    let isMaximized: Bool
    let setFraction: (Double) -> Void
    let panes: Panes

    @State private var dragFraction: Double?

    init(
        isLandscape: Bool,
        fraction: Double,
        isMaximized: Bool,
        setFraction: @escaping (Double) -> Void,
        @ViewBuilder panes: () -> Panes
    ) {
        self.isLandscape = isLandscape
        self.fraction = fraction
        self.isMaximized = isMaximized
        self.setFraction = setFraction
        self.panes = panes()
    }

    var body: some View {
        GeometryReader { proxy in
            let length = max(0, (isLandscape ? proxy.size.width : proxy.size.height) - SplitPaneLayout.dividerThickness)
            let shownFraction = SplitFraction.clamped(dragFraction ?? fraction, availableLength: length)

            SplitPaneLayout(isLandscape: isLandscape, fraction: shownFraction) {
                panes

                if !isMaximized {
                    DividerHandle(
                        isLandscape: isLandscape,
                        isDragging: dragFraction != nil,
                        fraction: shownFraction,
                        drag: { location in
                            guard length > 0 else { return }
                            let position = isLandscape ? location.x : location.y
                            dragFraction = SplitFraction.clamped(position / length, availableLength: length)
                        },
                        endDrag: {
                            if let dragFraction { setFraction(dragFraction) }
                            dragFraction = nil
                        },
                        set: { setFraction(SplitFraction.clamped($0, availableLength: length)) }
                    )
                    .layoutValue(key: SplitPaneLayout.IsDivider.self, value: true)
                    .zIndex(1)
                }
            }
            .coordinateSpace(.named(DividerHandle.coordinateSpace))
        }
    }
}

/// Places the first pane, the divider and the second pane along the longer side.
struct SplitPaneLayout: Layout {
    struct IsDivider: LayoutValueKey { static let defaultValue = false }
    struct IsMaximized: LayoutValueKey { static let defaultValue = false }

    static let dividerThickness: CGFloat = 1

    var isLandscape: Bool
    var fraction: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = Self.frames(in: bounds, isLandscape: isLandscape, fraction: fraction)
        var paneFrames = [frames.first, frames.second].makeIterator()
        for subview in subviews {
            let frame: CGRect
            if subview[IsDivider.self] {
                frame = frames.divider
            } else {
                // The hidden pane keeps its usual size, so restoring the split is instant.
                let splitFrame = paneFrames.next() ?? bounds
                frame = subview[IsMaximized.self] ? bounds : splitFrame
            }
            subview.place(at: frame.origin, proposal: ProposedViewSize(frame.size))
        }
    }

    static func frames(
        in bounds: CGRect,
        isLandscape: Bool,
        fraction: Double
    ) -> (first: CGRect, divider: CGRect, second: CGRect) {
        let edge: CGRectEdge = isLandscape ? .minXEdge : .minYEdge
        let available = max(0, (isLandscape ? bounds.width : bounds.height) - dividerThickness)
        let (first, rest) = bounds.divided(atDistance: available * fraction, from: edge)
        let (divider, second) = rest.divided(atDistance: dividerThickness, from: edge)
        return (first, divider, second)
    }
}

private struct DividerHandle: View {
    static let coordinateSpace = "split"

    let isLandscape: Bool
    let isDragging: Bool
    let fraction: Double
    let drag: (CGPoint) -> Void
    let endDrag: () -> Void
    let set: (Double) -> Void

    @GestureState private var isPressed = false

    var body: some View {
        Rectangle()
            .fill(isDragging ? Color.accentColor : Color(uiColor: .separator))
            .overlay {
                Color.clear
                    .frame(width: isLandscape ? 24 : nil, height: isLandscape ? nil : 24)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { set(0.5) }
                    .gesture(
                        // Measured against the whole split: the handle itself moves under the finger.
                        DragGesture(minimumDistance: 2, coordinateSpace: .named(Self.coordinateSpace))
                            .updating($isPressed) { _, state, _ in state = true }
                            .onChanged { drag($0.location) }
                    )
            }
            .onChange(of: isPressed) { _, isPressed in
                // Also runs when iOS cancels the drag, for example for a system gesture.
                if !isPressed { endDrag() }
            }
            .accessibilityElement()
            .accessibilityLabel("Pane divider")
            .accessibilityValue("\(Int((fraction * 100).rounded())) percent")
            .accessibilityHint("Swipe up or down to resize the panes")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: set(fraction + 0.05)
                case .decrement: set(fraction - 0.05)
                @unknown default: break
                }
            }
    }
}
