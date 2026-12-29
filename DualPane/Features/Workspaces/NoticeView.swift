import SwiftUI

/// A short message at the bottom of the workspace that goes away by itself.
struct NoticeView: View {
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    let notice: WorkspaceSession.Notice
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(notice.text)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
            if let action = notice.action {
                Button(action.title) {
                    dismiss()
                    action.perform()
                }
                .font(.footnote.weight(.semibold))
                .frame(minHeight: 32)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .onTapGesture(perform: dismiss)
        .task(id: notice.id) {
            // Finding the button takes longer with VoiceOver.
            try? await Task.sleep(for: .seconds(isVoiceOverOn ? 30 : 6))
            if !Task.isCancelled { dismiss() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("Notice")
    }
}
