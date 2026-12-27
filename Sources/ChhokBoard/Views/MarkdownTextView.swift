import AppKit
import ChhokBoardKit
import SwiftUI
import UniformTypeIdentifiers

final class MarkdownTextView: LiveTextView, @preconcurrency NSTextStorageDelegate {
    private var changed: NSRange?
    private var pieces: [LivePiece] = []
    private var views: [LiveBlockView?] = []
    private var page = LivePage(attachments: []) { _ in }
    private var loader = WebImageLoader.web()
    private var blockWidth = 0.0
    private var isPressed = false
    private var waiting: [Attachment] = []

    override var isEditable: Bool {
        didSet { if isEditable != oldValue { replaceViews(where: \.isBox) } }
    }

    func show(_ page: LivePage, loader: WebImageLoader) {
        let isSame = self.page.attachments == page.attachments
        self.page = page
        self.loader = loader
        if !isSame { replaceViews { !$0.isBox } }
    }

    override func style() {
        guard let storage = textStorage else { return }
        if storage.delegate !== self {
            storage.delegate = self
            changed = NSRange(location: 0, length: storage.length)
        }
        let cursor = isFocused && !isPressed ? selectedRange() : nil
        let new = LiveMarkdown.pieces(in: storage.string, cursor: cursor)
        let old = pieces
        var first = 0
        while first < min(old.count, new.count), old[first] == new[first] { first += 1 }
        var same = 0
        while same < min(old.count, new.count) - first, old[old.count - 1 - same] == new[new.count - 1 - same] { same += 1 }
        var last = new.count - same
        if let changed {
            var place = 0
            for index in new.indices {
                let end = place + new[index].length
                if place <= changed.upperBound, end >= changed.location {
                    first = min(first, index)
                    last = max(last, index + 1)
                }
                place = end
            }
        }
        changed = nil
        first = min(first, last)
        pieces = new
        let end = old.count - (new.count - last)
        updateViews(first..<max(first, end), with: first..<last)
        if first < last {
            apply(first..<last)
            invalidateIntrinsicContentSize()
        }
        useTypingStyle()
        needsLayout = true
    }

    override func focusMoved() {
        if isFocused, NSApp.currentEvent?.type == .leftMouseDown { return }
        if isFocused { restyle() } else { styleAfterPress() }
    }

    private func styleAfterPress() {
        DispatchQueue.main.async {
            guard !self.isFocused else { return }
            guard NSEvent.pressedMouseButtons == 0 else {
                return DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self.styleAfterPress() }
            }
            self.restyle()
        }
    }

    private func restyle() {
        guard !hasMarkedText(), textStorage?.editedMask.isEmpty == true, changed == nil else { return }
        style()
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        if !stillSelecting, isFocused, !isPressed { restyle() }
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command), let link = link(at: event) {
            NSWorkspace.shared.open(link)
            return
        }
        isPressed = true
        super.mouseDown(with: event)
        isPressed = false
        restyle()
    }

    private func link(at event: NSEvent) -> URL? {
        let place = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
        let text = string as NSString
        guard place < text.length else { return nil }
        let line = text.lineRange(for: NSRange(location: place, length: 0))
        return LiveMarkdown.link(at: place - line.location, in: text.substring(with: line))
    }

    private func useTypingStyle() {
        var place = 0
        let cursor = selectedRange().location
        var attributes = kind.attributes
        for piece in pieces {
            if cursor < place + piece.length || piece == pieces.last && cursor == place + piece.length && !piece.text.hasSuffix("\n") {
                let look = LiveLook.attributes(of: piece, height: 0, attributes: attributes)
                attributes[.font] = look.typing
                break
            }
            place += piece.length
        }
        typingAttributes = attributes
    }

    private func apply(_ range: Range<Int>) {
        guard let storage = textStorage else { return }
        var place = pieces[..<range.lowerBound].reduce(0) { $0 + $1.length }
        storage.beginEditing()
        for index in range {
            let piece = pieces[index]
            let height = views[index].map { $0.isBox ? 0 : $0.size(width: blockWidth).height } ?? 0
            let text = LiveLook.text(piece, height: height, attributes: kind.attributes)
            text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
                storage.setAttributes(attributes, range: NSRange(location: place + range.location, length: range.length))
            }
            place += piece.length
        }
        storage.endEditing()
    }

    private func content(of piece: LivePiece) -> LiveBlockView.Content? {
        if let block = piece.block {
            if piece.cursor == nil { return .block(block) }
            if case .image = block { return .block(block) }
            return nil
        }
        guard case .box(let done) = piece.lead.marker, !piece.showsLead else { return nil }
        let text = (piece.text as NSString).substring(from: piece.lead.length).trimmingCharacters(in: .whitespacesAndNewlines)
        return .box(done, name: String(MarkdownInline.attributed(text).characters))
    }

    private func updateViews(_ old: Range<Int>, with new: Range<Int>) {
        var spare = views[old].compactMap(\.self)
        let next = pieces[new].map { piece -> LiveBlockView? in
            guard let content = content(of: piece) else { return nil }
            if let index = spare.firstIndex(where: { $0.content == content }) { return spare.remove(at: index) }
            let view = makeView(content)
            addSubview(view)
            return view
        }
        views.replaceSubrange(old, with: next)
        spare.forEach { $0.removeFromSuperview() }
    }

    private func makeView(_ content: LiveBlockView.Content) -> LiveBlockView {
        weak var made: LiveBlockView?
        let view: LiveBlockView
        switch content {
        case .block(let block):
            let page = page, loader = loader
            view = LiveBlockView(content) { [weak self] width in
                AnyView(
                    PageBlock(block, attachments: page.attachments) { self?.page.zoom($0) }
                        .frame(width: max(width, 1), alignment: .leading)
                        .environment(\.webImageLoader, loader)
                )
            }
        case .box(let done, let name):
            let isEnabled = isEditable
            view = LiveBlockView(content) { [weak self] _ in
                AnyView(PageBox(name: name, done: done) { made.map { self?.tick($0) } }.disabled(!isEnabled))
            }
        }
        made = view
        view.pressed = { [weak self, weak view] event in view.map { self?.press($0, event) } }
        view.resized = { [weak self, weak view] in view.map { self?.resize($0) } }
        return view
    }

    private func replaceViews(where isOld: (LiveBlockView) -> Bool) {
        for index in views.indices {
            guard let old = views[index], isOld(old) else { continue }
            let view = makeView(old.content)
            views[index] = view
            replaceSubview(old, with: view)
            if !view.isBox { resize(view) }
        }
        needsLayout = true
    }

    private func resize(_ view: LiveBlockView) {
        guard let index = views.firstIndex(where: { $0 === view }), !hasMarkedText() else { return }
        apply(index..<index + 1)
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func fitBlocks(to width: Double) {
        guard width != blockWidth else { return }
        blockWidth = width
        for index in views.indices where views[index]?.isBox == false { apply(index..<index + 1) }
        needsLayout = true
    }

    private func tick(_ view: LiveBlockView) {
        guard isEditable, let index = views.firstIndex(where: { $0 === view }) else { return }
        let piece = pieces[index]
        finishLetter()
        showNewest()
        guard index < pieces.count, pieces[index].text == piece.text,
              let edit = pieces[index].toggle(at: start(of: index), selection: selectedRange()) else { return }
        apply(edit)
    }

    private func press(_ view: LiveBlockView, _ event: NSEvent) {
        guard let index = views.firstIndex(where: { $0 === view }), let block = pieces[index].block else { return }
        var place = start(of: index)
        if case .table(_, _, let rows) = block {
            let row = min(max(Int(convert(event.locationInWindow, from: nil).y - view.frame.minY) * (rows.count + 1) / max(Int(view.frame.height), 1), 0), rows.count)
            let lines = pieces[index].text.components(separatedBy: "\n")
            place += lines.prefix(row == 0 ? 0 : row + 1).reduce(0) { $0 + $1.utf16.count + 1 }
        }
        if window?.firstResponder !== self { window?.makeFirstResponder(self) }
        setSelectedRange((string as NSString).lineEnd(at: place))
        restyle()
    }

    private func start(of index: Int) -> Int {
        pieces[..<index].reduce(0) { $0 + $1.length }
    }

    override func layout() {
        super.layout()
        guard views.contains(where: { $0 != nil }), let layout = textLayoutManager else { return }
        var place = 0
        for (piece, view) in zip(pieces, views) {
            defer { place += piece.length }
            guard let view, let location = layout.location(layout.documentRange.location, offsetBy: place),
                  let fragment = layout.textLayoutFragment(for: location) else { continue }
            let origin = textContainerOrigin, line = fragment.layoutFragmentFrame
            let left = origin.x + kind.padding + LiveLook.left(of: piece)
            if view.isBox {
                let size = view.size(width: 0)
                view.frame = NSRect(x: left, y: origin.y + line.minY + (24 - size.height) / 2, width: size.width, height: size.height)
            } else {
                let size = view.size(width: blockWidth)
                let bottom = origin.y + line.maxY - LiveLook.space
                view.frame = NSRect(x: left, y: bottom - size.height, width: blockWidth, height: size.height)
            }
        }
    }

    override func accessibilityChildren() -> [Any]? {
        (super.accessibilityChildren() ?? []) + views.compactMap(\.self)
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
        guard window != nil, isEditable else { return }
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

private extension NSString {
    func lineEnd(at place: Int) -> NSRange {
        var end = 0
        getLineStart(nil, end: nil, contentsEnd: &end, for: NSRange(location: min(place, length), length: 0))
        return NSRange(location: end, length: 0)
    }
}
