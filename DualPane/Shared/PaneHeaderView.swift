import SwiftUI

struct PaneHeaderView: View {
    @Bindable var pane: PaneState
    let paneLabel: String
    let isMaximized: Bool
    let isCompact: Bool
    let toggleMaximize: () -> Void

    var body: some View {
        Group {
            if isCompact {
                HStack(spacing: 2) {
                    contentTypeMenu(controlSize: 28)

                    Text(pane.headerTitle)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    maximizeButton(controlSize: 28)
                }
                .padding(.horizontal, 2)
                .frame(height: 28)
            } else {
                HStack(spacing: 8) {
                    contentTypeMenu(controlSize: 32)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(paneLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(pane.headerTitle)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    maximizeButton(controlSize: 32)
                }
                .padding(.horizontal, 8)
                .frame(minHeight: 44)
            }
        }
        .background {
            if isCompact {
                Rectangle().fill(.ultraThinMaterial)
            } else {
                Color(uiColor: .secondarySystemBackground)
            }
        }
        .overlay(alignment: .bottom) {
            if isCompact { Divider() }
        }
        .accessibilityIdentifier("\(paneLabel) header \(isCompact ? "compact" : "standard")")
    }

    private func contentTypeMenu(controlSize: CGFloat) -> some View {
        Menu {
            ForEach(PaneContentType.allCases.filter { $0 != .empty }) { type in
                Button {
                    pane.contentType = type
                } label: {
                    Label(type.label, systemImage: type.systemImage)
                }
            }

            if pane.contentType != .empty {
                Divider()
                Button {
                    pane.contentType = .empty
                } label: {
                    Label("Show Empty Pane", systemImage: PaneContentType.empty.systemImage)
                }
            }
        } label: {
            Label(pane.contentType.label, systemImage: pane.contentType.systemImage)
                .labelStyle(.iconOnly)
                .frame(width: controlSize, height: controlSize)
        }
        .accessibilityLabel("Choose content for \(paneLabel)")
    }

    private func maximizeButton(controlSize: CGFloat) -> some View {
        Button(action: toggleMaximize) {
            Image(systemName: isMaximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                .frame(width: controlSize, height: controlSize)
        }
        .accessibilityLabel(isMaximized ? "Restore split" : "Maximize \(paneLabel)")
    }
}
