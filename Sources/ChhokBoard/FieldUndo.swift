import AppKit

final class FieldUndo: NSObject {
    static let shared = FieldUndo()

    func start() {
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(announceChange), name: name, object: nil)
        }
    }

    @objc private func announceChange(_ notification: Notification) {
        guard let manager = notification.object as? UndoManager else { return }
        for window in NSApp.windows { announce(manager, in: window.contentView) }
    }

    private func announce(_ manager: UndoManager, in view: NSView?) {
        if let view = view as? NSTextView, view.undoManager === manager { view.didChangeText() }
        for view in view?.subviews ?? [] { announce(manager, in: view) }
    }
}
