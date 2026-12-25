import AppKit
import ChhokBoardKit

enum AttachmentPaste {
    static var isAvailable: Bool {
        PastedContent.hasFiles(on: .general) || PastedContent.hasImage(on: .general)
    }

    static var replacesText: Bool {
        PastedContent.hasFiles(on: .general)
            || PastedContent.hasImage(on: .general) && NSPasteboard.general.availableType(from: [.string]) == nil
    }
}

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action != #selector(paste) || pasteTarget != nil && AttachmentPaste.isAvailable
    }

    @objc func paste(_ sender: Any?) {
        guard let key = pasteTarget, let content = PastedContent(.general) else { return }
        Task { _ = await model.paste(content, to: key) }
    }

    private var pasteTarget: TaskKey? {
        guard let window = NSApp.keyWindow, window.identifier?.rawValue == "main", window.attachedSheet == nil,
              let key = model.openTask, model.tasks[key] != nil, !model.isMovingToTrash(key) else { return nil }
        return key
    }
}
