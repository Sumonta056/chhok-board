import AppKit
import ChhokBoardKit
import UniformTypeIdentifiers

final class MarkdownTextView: LiveTextView, @preconcurrency NSTextStorageDelegate {
    var isKept = false

    private var changed: NSRange?
    private var fences: [String] = []
    private var waiting: [Attachment] = []

    override func style() {
        guard let storage = textStorage else { return }
        if storage.delegate !== self {
            storage.delegate = self
            changed = NSRange(location: 0, length: storage.length)
        }
        guard let changed else { return }
        self.changed = nil
        let part = MarkdownStyler.part(of: storage.string, changed: changed, fences: fences)
        fences = part.fences
        let text = MarkdownLook.text((storage.string as NSString).substring(with: part.range), part: part, attributes: kind.attributes)
        storage.beginEditing()
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            storage.setAttributes(attributes, range: NSRange(location: part.range.location + range.location, length: range.length))
        }
        storage.endEditing()
    }

    func textStorage(
        _ storage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions, range: NSRange, changeInLength change: Int
    ) {
        guard mask.contains(.editedCharacters) else { return }
        let old = changed ?? NSRange(location: range.location, length: 0)
        let start = min(old.location, range.location)
        let end = min(max(old.upperBound + change, range.upperBound), storage.length)
        changed = NSRange(location: start, length: end - start)
    }

    override func didChangeText() {
        super.didChangeText()
        DispatchQueue.main.async { self.addWaitingLinks() }
    }

    override func insertNewline(_ sender: Any?) {
        apply(MarkdownEditing.newLine(in: string, selection: selectedRange()))
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let keys = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard keys == .command, window?.firstResponder === self, isEditable, !hasMarkedText(),
              let marker = [event.characters, event.charactersIgnoringModifiers].lazy
                  .compactMap({ ["b": "**", "i": "*"][$0?.lowercased()] }).first else {
            return super.performKeyEquivalent(with: event)
        }
        apply(MarkdownEditing.wrap(marker, in: string, selection: selectedRange()))
        return true
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard let drop = fileDrop(of: sender) else { return super.performDragOperation(sender) }
        if window?.firstResponder !== self {
            let place = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
            setSelectedRange(NSRange(location: place, length: 0))
        }
        let selection = selectedRange()
        return drop.take(from: sender.draggingPasteboard) { self.addLinks(to: $0, of: drop.key, over: selection) }
    }

    func addLinks(to files: [Attachment], of key: TaskKey, over selection: NSRange?) {
        guard let drop = fileDrop, drop.key == key else { return }
        if window == nil {
            guard isKept else { return }
            isEditable = drop.canWrite
            showNewest()
        }
        guard isEditable else { return }
        waiting += files.filter { UTType(filenameExtension: $0.url.pathExtension)?.conforms(to: .image) == true }
        guard !waiting.isEmpty else { return }
        if !hasMarkedText(), selectedRange() != selection {
            setSelectedRange(NSRange(location: selectedRange().upperBound, length: 0))
        }
        addWaitingLinks()
    }

    private func addWaitingLinks() {
        guard !waiting.isEmpty, !hasMarkedText() else { return }
        let files = waiting
        waiting = []
        for file in files { apply(MarkdownEditing.image(file, in: string, selection: selectedRange())) }
    }

    private func apply(_ edit: TextEdit) {
        breakUndoCoalescing()
        guard shouldChangeText(in: edit.range, replacementString: edit.replacement) else { return }
        textStorage?.replaceCharacters(in: edit.range, with: edit.replacement)
        setSelectedRange(edit.selection)
        didChangeText()
        breakUndoCoalescing()
    }
}

private enum MarkdownLook {
    static func text(_ text: String, part: StyledPart, attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text, attributes: attributes)
        for item in part.styles {
            let range = NSRange(location: item.range.location - part.range.location, length: item.range.length)
            switch item.style {
            case .heading: setFont(of: result, in: range, size: 16, isBold: true)
            case .bold: setFont(of: result, in: range, isBold: true)
            case .italic: setFont(of: result, in: range, isItalic: true)
            case .strike: result.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
            case .code:
                result.addAttributes([
                    .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular), .foregroundColor: NSColor(.accentInk),
                ], range: range)
            case .link: result.addAttribute(.foregroundColor, value: NSColor(.accentInk), range: range)
            case .marker: result.addAttribute(.foregroundColor, value: NSColor(.muted), range: range)
            }
        }
        return result
    }

    private static func setFont(
        of text: NSMutableAttributedString, in range: NSRange, size: Double? = nil, isBold: Bool = false, isItalic: Bool = false
    ) {
        text.enumerateAttribute(.font, in: range) { font, range, _ in
            guard let font = font as? NSFont, !font.isFixedPitch else { return }
            let isBold = isBold || font.fontName.contains("DemiBold")
            let isItalic = isItalic || font.fontName.contains("Italic")
            let name = "AvenirNext-" + (isBold ? "DemiBold" : "Medium") + (isItalic ? "Italic" : "")
            let size = size ?? font.pointSize
            text.addAttribute(.font, value: NSFont(name: name, size: size) ?? .systemFont(ofSize: size), range: range)
        }
    }
}
