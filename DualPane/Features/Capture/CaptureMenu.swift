import UIKit

/// The "Add to Note" items in the menu that appears over selected text.
@MainActor
enum CaptureMenu {
    static func insert(
        into builder: UIMenuBuilder,
        for responder: UIResponder,
        add: @escaping (_ withComment: Bool) -> Void
    ) {
        guard builder.system == .context,
              responder.canPerformAction(#selector(UIResponderStandardEditActions.copy(_:)), withSender: nil) else {
            return
        }
        let menu = UIMenu(options: .displayInline, children: [
            UIAction(title: "Add to Note", image: UIImage(systemName: "note.text.badge.plus")) { _ in add(false) },
            UIAction(title: "Add with Comment…", image: UIImage(systemName: "text.bubble")) { _ in add(true) }
        ])
        builder.insertSibling(menu, afterMenu: .standardEdit)
    }
}
