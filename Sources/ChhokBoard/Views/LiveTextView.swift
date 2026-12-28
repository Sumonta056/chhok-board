import AppKit
import ChhokBoardKit

class LiveTextView: NSTextView, @preconcurrency NSTextLayoutManagerDelegate {
    private static weak var unfinished: LiveTextView?

    static func finishLetter() {
        unfinished?.finishLetter()
    }

    static var unfinishedItem: UUID? {
        unfinished.flatMap { $0.hasMarkedText() ? $0.item : nil }
    }

    var item: UUID?
    var letterEnded: () -> Void = {}
    var fileDrop: FileDrop?
    var focusTaken: () -> Void = {}
    var newest: () -> String? = { nil }
    var send: (String, String) -> Void = { _, _ in }
    var focusChanged: (Bool) -> Void = { _ in }
    var handles: (Selector) -> Bool = { _ in false }

    var isMuted = false {
        didSet {
            guard isMuted != oldValue else { return }
            typingAttributes = attributes
            textStorage?.addAttributes(attributes, range: NSRange(location: 0, length: string.utf16.count))
            needsDisplay = true
        }
    }

    var wantsFocus = false {
        didSet { if wantsFocus, !oldValue { takeFocus() } }
    }

    private(set) var isFocused = false {
        didSet {
            updateDragTypeRegistration()
            focusChanged(isFocused)
            focusMoved()
        }
    }

    private let content = NSTextContentStorage()
    private let undoSteps = UndoManager()
    private(set) var kind = LiveTextKind.editor
    private var typed = TypedText("")
    private var first = ""
    private var cursorToShow: Int?
    private var measured: (width: Double, height: Double)?

    convenience init(_ text: String, name: String, kind: LiveTextKind) {
        let layout = NSTextLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        layout.textContainer = container
        self.init(frame: .zero, textContainer: container)
        content.addTextLayoutManager(layout)
        self.kind = kind
        typed = TypedText(text)
        first = text
        layout.delegate = self
        container.widthTracksTextView = true
        container.lineFragmentPadding = kind.padding
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        drawsBackground = false
        usesFontPanel = false
        usesRuler = false
        isVerticallyResizable = false
        font = kind.font
        textColor = NSColor(.ink)
        selectedTextAttributes = [.backgroundColor: NSColor.selectedTextBackgroundColor]
        defaultParagraphStyle = kind.paragraph
        typingAttributes = kind.attributes
        setAccessibilityLabel(name)
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        if let hint = kind.hint {
            writingToolsBehavior = .limited
            setAccessibilityRole(.textField)
            setAccessibilityPlaceholderValue(hint.string)
        } else {
            isAutomaticTextReplacementEnabled = false
            isAutomaticSpellingCorrectionEnabled = false
            isAutomaticLinkDetectionEnabled = false
            isAutomaticDataDetectionEnabled = false
            usesFindBar = true
            isIncrementalSearchingEnabled = true
        }
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(didChangeText), name: name, object: undoSteps)
        }
        write(text)
    }

    var field: TaskField { kind.field }

    override var undoManager: UndoManager? { undoSteps }

    override func paste(_ sender: Any?) {
        if AttachmentPaste.replacesText, let app = NSApp.delegate, NSApp.sendAction(#selector(AppDelegate.paste), to: app, from: self) { return }
        super.paste(sender)
    }

    @objc func undo(_ sender: Any?) {
        undoSteps.undo()
    }

    @objc func redo(_ sender: Any?) {
        undoSteps.redo()
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(undo): undoSteps.canUndo
        case #selector(redo): undoSteps.canRedo
        case #selector(paste) where isEditable && AttachmentPaste.replacesText: true
        default: super.validateUserInterfaceItem(item)
        }
    }

    func textLayoutManager(_ manager: NSTextLayoutManager, textLayoutFragmentFor location: NSTextLocation, in element: NSTextElement) -> NSTextLayoutFragment {
        let fragment = LiftedTextFragment(textElement: element, range: element.elementRange)
        let paragraph = (element as? NSTextParagraph)?.attributedString
        if let paragraph, paragraph.length > 0 {
            fragment.look = paragraph.attribute(.lineLook, at: 0, effectiveRange: nil) as? LineLook
        }
        fragment.lift = fragment.look?.lift ?? kind.lift
        return fragment
    }

    func showNewest() {
        let shown = fastText
        guard let new = typed.show(newest() ?? typed.text, over: shown, isUnfinished: hasMarkedText()) else { return }
        first = new
        let selected = selectedRange()
        let place = isFocused || !kind.isField || window == nil ? TextPlace.moved(selected.location..<NSMaxRange(selected), from: shown, to: new) : 0..<0
        write(new)
        setSelectedRange(NSRange(location: place.lowerBound, length: place.count))
        if cursorToShow != nil { showCursor(at: place.upperBound) }
        undoSteps.removeAllActions()
    }

    func height(width: Double) -> Double {
        if let measured, measured.width == width { return measured.height }
        guard let container = textContainer, let layout = textLayoutManager else { return 0 }
        if container.size.width != width { container.size.width = width }
        fitBlocks(to: width - kind.padding * 2)
        defer { if bounds.width > 0, width != bounds.width { container.size.width = bounds.width } }
        layout.ensureLayout(for: layout.documentRange)
        let height = max(layout.usageBoundsForTextContainer.maxY.rounded(.up), kind.minHeight)
        measured = (width, height)
        return height
    }

    override func invalidateIntrinsicContentSize() {
        measured = nil
        super.invalidateIntrinsicContentSize()
    }

    func style() {}

    func focusMoved() {}

    func fitBlocks(to width: Double) {}

    func finishLetter() {
        guard hasMarkedText() else { return }
        unmarkText()
        style()
        invalidateIntrinsicContentSize()
        type()
        inputContext?.discardMarkedText()
    }

    override func didChangeText() {
        super.didChangeText()
        if !hasMarkedText() { style() }
        invalidateIntrinsicContentSize()
        needsDisplay = true
        if !hasMarkedText() { type() }
        showCursor(at: NSMaxRange(selectedRange()))
        DispatchQueue.main.async {
            if !self.hasMarkedText() { self.letterEnded() }
            self.showNewest()
        }
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        Self.unfinished = self
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        isFocused = true
        switch kind {
        case .title, .tags: selectAll(nil)
        case .item: setSelectedRange(NSRange(location: string.utf16.count, length: 0))
        case .editor: setSelectedRange(selectedRange())
        }
        return true
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        finishLetter()
        showNewest()
        isFocused = false
        clean()
        return true
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting || !isFocused)
    }

    override func viewWillMove(toWindow window: NSWindow?) {
        if window == nil { finishLetter() }
        super.viewWillMove(toWindow: window)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if wantsFocus { takeFocus() }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        kind.isField
    }

    override func layout() {
        super.layout()
        guard let cursorToShow, let layout = textLayoutManager,
              let cursor = layout.location(layout.documentRange.location, offsetBy: min(cursorToShow, string.utf16.count)) else { return }
        layout.ensureLayout(for: layout.documentRange)
        var place = NSRect.zero
        layout.enumerateTextSegments(in: NSTextRange(location: cursor), type: .standard) { _, frame, _, _ in
            place = frame
            return false
        }
        guard place.maxY <= bounds.maxY else { return }
        self.cursorToShow = nil
        scrollToVisible(place)
    }

    override func updateDragTypeRegistration() {
        if kind.isField, !isFocused { unregisterDraggedTypes() } else { super.updateDragTypeRegistration() }
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        fileDrop(of: sender)?.enter() ?? super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        fileDrop(of: sender)?.enter() ?? super.draggingUpdated(sender)
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        if let drop = sender.flatMap(fileDrop) { drop.leave() } else { super.draggingExited(sender) }
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        fileDrop(of: sender) != nil || super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        fileDrop(of: sender)?.take(from: sender.draggingPasteboard) ?? super.performDragOperation(sender)
    }

    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        if sender.flatMap(fileDrop) == nil { super.concludeDragOperation(sender) }
    }

    override func doCommand(by selector: Selector) {
        if handles(selector) { return }
        switch selector {
        case #selector(insertTab): window?.selectKeyView(following: self)
        case #selector(insertBacktab): window?.selectKeyView(preceding: self)
        case #selector(insertNewline) where kind.isField: window?.makeFirstResponder(nil)
        default:
            let old = selectedRange()
            super.doCommand(by: selector)
            showMovedEnd(from: old, to: selectedRange())
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, let hint = kind.hint else { return }
        hint.draw(in: bounds.insetBy(dx: kind.padding, dy: 0))
    }

    private func showMovedEnd(from old: NSRange, to new: NSRange) {
        guard new != old else { return }
        let ends = [old.location, NSMaxRange(old)]
        showCursor(at: ends.contains(NSMaxRange(new)) && !ends.contains(new.location) ? new.location : NSMaxRange(new))
    }

    private func showCursor(at place: Int) {
        guard isFocused else { return }
        cursorToShow = place
        needsLayout = true
    }

    private var fastText: String {
        let text = string as NSString
        var units = [unichar](repeating: 0, count: text.length)
        text.getCharacters(&units, range: NSRange(location: 0, length: units.count))
        return String(decoding: units, as: UTF16.self)
    }

    private func type() {
        let text = fastText
        guard text != typed.text else { return }
        typed.type(text, newest: newest() ?? typed.text) {
            send($0, first)
            return newest()
        }
    }

    private func clean() {
        first = newest() ?? first
        if kind.isField { setSelectedRange(NSRange(location: 0, length: 0)) }
        guard typed.text.plainLineEnds != first else { return }
        typed = TypedText(first)
        let all = NSRange(location: 0, length: string.utf16.count)
        guard shouldChangeText(in: all, replacementString: first) else { return }
        write(first)
        didChangeText()
    }

    private var attributes: [NSAttributedString.Key: Any] {
        kind.attributes.merging([.foregroundColor: NSColor(isMuted ? .muted : .ink)]) { $1 }
    }

    func fileDrop(of drag: any NSDraggingInfo) -> FileDrop? {
        PastedContent.hasFiles(on: drag.draggingPasteboard) ? fileDrop : nil
    }

    private func takeFocus() {
        DispatchQueue.main.async {
            guard self.wantsFocus, let window = self.window else { return }
            self.wantsFocus = false
            if window.firstResponder !== self { window.makeFirstResponder(self) }
            self.focusTaken()
        }
    }

    private func write(_ text: String) {
        textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attributes))
        style()
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }
}
