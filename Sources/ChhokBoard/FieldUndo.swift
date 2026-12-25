import AppKit

final class FieldUndo: NSObject {
    static let shared = FieldUndo()

    func start() {
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(announceChange), name: name, object: nil)
        }
    }

    func clear() {
        NSApp.windows
            .filter { $0.attachedSheet == nil }
            .compactMap { $0.firstResponder as? NSTextView }
            .first(where: \.isFieldEditor)?
            .undoManager?
            .removeAllActions()
    }

    @objc private func announceChange(_ notification: Notification) {
        guard let manager = notification.object as? UndoManager else { return }
        NSApp.windows
            .compactMap { $0.firstResponder as? NSTextView }
            .first { $0.isFieldEditor && $0.undoManager === manager }?
            .didChangeText()
    }
}
