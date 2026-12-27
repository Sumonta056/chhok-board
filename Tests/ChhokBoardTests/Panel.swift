import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import SwiftUI
import Testing

@Suite(.serialized) enum ViewTests {}

nonisolated let key = TaskKey(project: "home", id: "t1")
nonisolated let other = TaskKey(project: "home", id: "t2")
nonisolated let start = "First line\n\nThe quick brown fox jumps\n\nLast line\n"

private struct PanelHost: View {
    let model: BoardModel

    var body: some View {
        if let task = model.tasks[key] {
            TaskPanel(key: key, task: task)
        }
    }
}

private struct BoardHost: View {
    let model: BoardModel
    let state: WindowState

    var body: some View {
        RootView()
            .environment(model)
            .environment(state)
            .defaultAppStorage(UserDefaults(suiteName: "ChhokBoardTests-\(UUID().uuidString)") ?? .standard)
    }
}

nonisolated enum Field: String, CaseIterable, CustomTestStringConvertible {
    case title, tags, description

    var testDescription: String { rawValue }

    var word: String {
        switch self {
        case .title: "Alpha"
        case .tags: "Design"
        case .description: "brown"
        }
    }

    func text(of task: BoardTask) -> String {
        switch self {
        case .title: task.title
        case .tags: task.tags.joined(separator: ", ")
        case .description: task.description
        }
    }
}

nonisolated enum BoardField: String, CaseIterable, CustomTestStringConvertible {
    case search, newTask

    var testDescription: String { rawValue }
}

final class Panel {
    let app: TestApplication
    let model: BoardModel
    let window: HiddenWindow
    let state: WindowState
    private let root: URL

    init(
        showsBoard: Bool = false, width: Double? = nil, text: String = start, delegate: AppDelegate? = nil,
        state: WindowState = WindowState(), trash: ViewTrash? = nil, opensEditor: Bool = true
    ) async throws {
        self.state = state
        app = try #require(TestApplication.start())
        root = delegate == nil
            ? FileManager.default.temporaryDirectory.appending(path: "ChhokBoardTests-\(UUID().uuidString)") : AppPaths.root
        try FileManager.default.createDirectory(at: root.appending(path: "home"), withIntermediateDirectories: true)
        try Data("---\nname: Home\n---\n".utf8).write(to: root.appending(path: "home/project.md"))
        let disk = if let trash { BoardDisk(root: root, moveToTrash: trash.take) } else { BoardDisk(root: root) }
        model = delegate?.model
            ?? BoardModel(disk: disk, saveDelay: .seconds(60), changes: { _ in AsyncStream { _ in } })
        window = HiddenWindow(contentRect: NSRect(x: 0, y: 0, width: width ?? (showsBoard ? 1400 : 600), height: 900), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        app.testWindow = window
        try write(text)
        await model.start()
        try #require(model.tasks[key]?.description == text)
        if showsBoard {
            model.page = .project(key.project)
            model.openTask = key
            window.contentView = NSHostingView(rootView: BoardHost(model: model, state: state))
        } else {
            window.contentView = NSHostingView(rootView: PanelHost(model: model).environment(model).environment(state))
        }
        window.contentView?.layoutSubtreeIfNeeded()
        guard opensEditor else {
            await settle()
            return
        }
        try await openEditor()
        try #require(await waits { self.text(of: .description) == text })
    }

    func openEditor() async throws {
        await draws()
        guard text(of: .description) == nil else { return }
        try pressButton("Write")
        try #require(await waits { self.text(of: .description) != nil }, "The button Write does not open the editor")
        await draws()
        try #require(window.makeFirstResponder(nil))
        await draws()
    }

    func close() {
        window.makeFirstResponder(nil)
        window.contentView = nil
        window.close()
        app.testWindow = nil
        app.sentEvent = nil
        try? FileManager.default.removeItem(at: root)
    }

    func write(_ text: String, title: String = "Alpha beta", tags: String = "Bug, Design") throws {
        try Data("---\ntitle: \(title)\nstatus: To Do\ntags: [\(tags)]\norder: 1000\n---\n\n\(text)".utf8)
            .write(to: root.appending(path: "home/t1.md"), options: .atomic)
    }

    func editor() async throws -> NSTextView { try await editor(of: .description) }

    func tagsEditor() async throws -> NSTextView { try await editor(of: .tags) }

    func titleEditor() async throws -> NSTextView { try await editor(of: .title) }

    func editor(of field: Field) async throws -> NSTextView { try await editor(in: view(of: field)) }

    func editor(of field: BoardField) async throws -> NSTextView { try await editor(in: view(of: field)) }

    func view(of field: Field) throws -> NSView {
        try #require(panelViews[field], "The panel does not have three text fields")
    }

    func view(of field: BoardField) throws -> NSView {
        let panel = Array(panelViews.values)
        let fields = textViews.filter { !panel.contains($0) }
        return try #require(fields.first { (Self.scrollViews(around: $0).isEmpty) == (field == .search) })
    }

    func text(of field: Field) -> String? { panelViews[field].map(Self.text) }

    func text(of field: BoardField) throws -> String { try Self.text(of: view(of: field)) }

    var focusedField: Field? {
        panelViews.first { window.firstResponder === $0.value || (window.firstResponder as? NSTextView)?.delegate === $0.value }?.key
    }

    func isFocused(_ field: BoardField) throws -> Bool {
        let view = try self.view(of: field)
        return window.firstResponder === view || (window.firstResponder as? NSTextView)?.delegate === view
    }

    func scroll(_ field: Field, over boardField: BoardField) async throws {
        let view = try self.view(of: field)
        let other = try self.view(of: boardField)
        let scroll = try #require(Self.scrollViews(around: view).last)
        let place = scroll.contentView.convert(other.convert(other.bounds, to: nil), from: nil)
        let frame = scroll.contentView.convert(view.bounds, from: view)
        let step = field == .description ? 60 : (frame.height - place.height) / 2
        scroll.contentView.scroll(to: NSPoint(x: 0, y: scroll.contentView.bounds.minY + frame.minY + step - place.minY))
        scroll.reflectScrolledClipView(scroll.contentView)
        await settle()
        let shown = view.convert(view.bounds, to: nil)
        try #require(shown.insetBy(dx: 0, dy: -8).contains(other.convert(other.bounds, to: nil)), "The field is not below the panel")
    }

    func click(_ field: Field) async throws {
        try #require(window.isOutsideTheScreens)
        let view = try self.view(of: field)
        let frame = view.convert(view.bounds, to: nil)
        let place = NSPoint(x: frame.minX + 30, y: frame.maxY - 10)
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(
                with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
            ))
        }
        let up = try event(.leftMouseUp)
        let down = try event(.leftMouseDown)
        app.nextEvents = [up]
        try withoutHeldKeys {
            window.sendEvent(down)
            app.nextEvents.forEach(window.sendEvent)
        }
        app.nextEvents = []
        await settle()
    }

    private func withoutHeldKeys(_ action: () -> Void) throws {
        let flags = try #require(class_getClassMethod(NSEvent.self, #selector(getter: NSEvent.modifierFlags)))
        let noKeys: @convention(block) (AnyObject) -> UInt = { _ in 0 }
        let replacement = imp_implementationWithBlock(noKeys)
        let real = method_setImplementation(flags, replacement)
        defer {
            method_setImplementation(flags, real)
            imp_removeBlock(replacement)
        }
        action()
    }

    func click(at place: NSPoint, count: Int = 1) throws {
        try #require(window.isOutsideTheScreens)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try event(type, at: place, count: count)
            app.sentEvent = event
            try withoutHeldKeys { window.sendEvent(event) }
        }
    }

    func event(_ type: NSEvent.EventType, at place: NSPoint, count: Int) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(
            with: type, location: window.convertPoint(fromScreen: place), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 1, clickCount: count, pressure: type == .leftMouseDown ? 1 : 0
        ))
    }

    func takesFirstClick(_ field: Field) throws -> Bool {
        let view = try self.view(of: field)
        let frame = view.convert(view.bounds, to: nil)
        let content = try #require(window.contentView)
        let place = content.convert(NSPoint(x: frame.minX + 30, y: frame.maxY - 10), from: nil)
        let hit = try #require(content.hitTest(content.superview.map { content.convert(place, to: $0) } ?? place))
        try #require(hit === view || hit.isDescendant(of: view) || view.isDescendant(of: hit))
        return hit.acceptsFirstMouse(for: nil)
    }

    func scroll(to place: Double) async throws {
        let scroll = try panelScroll
        scroll.contentView.scroll(to: NSPoint(x: 0, y: place))
        scroll.reflectScrolledClipView(scroll.contentView)
        await settle()
        let shown = try scrollPlace
        try #require(abs(shown - place) < 1)
    }

    var scrollPlace: Double {
        get throws { try panelScroll.contentView.bounds.minY }
    }

    var lastScrollPlace: Double {
        get throws {
            let scroll = try panelScroll
            return try #require(scroll.documentView).frame.height - scroll.contentView.bounds.height
        }
    }

    func showsCursor(in editor: NSTextView) throws -> Bool {
        let layout = try #require(editor.textLayoutManager)
        let end = try #require(layout.location(layout.documentRange.location, offsetBy: NSMaxRange(editor.selectedRange())))
        layout.ensureLayout(for: layout.documentRange)
        var place: CGRect?
        layout.enumerateTextSegments(in: NSTextRange(location: end), type: .standard) { _, frame, _, _ in
            place = frame
            return false
        }
        let origin = editor.textContainerOrigin
        let cursor = editor.convert(try #require(place).offsetBy(dx: origin.x, dy: origin.y), to: nil)
        try #require(cursor.height > 10, "The cursor has no place")
        let shown = try panelScroll.contentView
        let frame = shown.convert(shown.bounds, to: nil)
        return cursor.minY >= frame.minY - 4 && cursor.maxY <= frame.maxY + 4
    }

    private var panelScroll: NSScrollView {
        get throws { try #require(Self.scrollViews(around: view(of: .description)).last) }
    }

    func press(_ key: Key) async throws {
        try await press(key.characters, code: key.code, modifiers: key == .shiftTab ? .shift : [])
    }

    func press(_ characters: String, code: UInt16, modifiers: NSEvent.ModifierFlags = []) async throws {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = try #require(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
            ))
            window.sendEvent(event)
        }
        await settle()
    }

    func quit(_ delegate: AppDelegate, answer: String = "Close") async throws -> Bool {
        app.closeAnswers = []
        app.alerts = 0
        app.alertAnswer = answer
        switch delegate.applicationShouldTerminate(app) {
        case .terminateNow: return true
        case .terminateLater:
            try #require(await waits { !app.closeAnswers.isEmpty }, "The app does not answer")
            try #require(app.closeAnswers.count == 1)
            return app.closeAnswers[0]
        default: return false
        }
    }

    func chooseInEditMenu(_ command: EditCommand) async -> Bool {
        let menu = NSMenu(title: "Edit")
        menu.addItem(withTitle: command.rawValue, action: Selector((command.rawValue + ":")), keyEquivalent: "")
        menu.update()
        guard menu.items[0].isEnabled else { return false }
        menu.performActionForItem(at: 0)
        await settle()
        return true
    }

    func undoAll() {
        let managers = [(window.firstResponder as? NSTextView)?.undoManager, window.undoManager].compactMap(\.self)
        for manager in managers {
            for _ in 0..<5 where manager.canUndo { manager.undo() }
        }
    }

    func moveFocus(to view: NSView) throws {
        try #require(window.makeFirstResponder(view))
    }

    func write(file: String, to name: String = "t1.md") throws {
        try Data(file.utf8).write(to: root.appending(path: "home/\(name)"), options: .atomic)
    }

    func remove(_ name: String) throws {
        try FileManager.default.removeItem(at: root.appending(path: "home/\(name)"))
    }

    func removeProject() throws {
        try FileManager.default.removeItem(at: root.appending(path: "home"))
    }

    func writeProject(_ id: String, name: String) throws {
        try FileManager.default.createDirectory(at: root.appending(path: id), withIntermediateDirectories: true)
        try Data("---\nname: \(name)\n---\n".utf8).write(to: root.appending(path: "\(id)/project.md"))
    }

    func file() throws -> TaskOnDisk {
        try Self.file(root.appending(path: "home/t1.md"))
    }

    private static func file(_ url: URL) throws -> TaskOnDisk {
        TaskOnDisk(
            content: try Data(contentsOf: url),
            changed: try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        )
    }

    func files() throws -> [String: TaskOnDisk] {
        let folder = root.appending(path: "home")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        return try Dictionary(uniqueKeysWithValues: names.map { ($0, try Self.file(folder.appending(path: $0))) })
    }

    func setReadOnly(_ isReadOnly: Bool) throws {
        let folder = root.appending(path: "home").path
        try FileManager.default.setAttributes([.posixPermissions: isReadOnly ? 0o555 : 0o755], ofItemAtPath: folder)
    }

    func write(_ id: String, order: Int) throws {
        try Data("---\ntitle: Task \(id)\nstatus: To Do\norder: \(order)\n---\n".utf8)
            .write(to: root.appending(path: "home/\(id).md"), options: .atomic)
    }

    func writeOther() throws {
        try Data("---\ntitle: Other\nstatus: To Do\norder: 2000\n---\n\nOther text\n".utf8)
            .write(to: root.appending(path: "home/t2.md"), options: .atomic)
    }

    func savedTasks() async throws -> [TaskKey: BoardTask] {
        await settle()
        await model.flush()
        return try await fileTasks()
    }

    func fileTasks() async throws -> [TaskKey: BoardTask] { try await BoardDisk(root: root).load().tasks }

    private func editor(in view: NSView) async throws -> NSTextView {
        try moveFocus(to: view)
        await draws()
        return try #require(window.firstResponder as? NSTextView)
    }

    func select(_ word: String, in editor: NSTextView) async {
        editor.setSelectedRange(NSString(string: editor.string).range(of: word))
        await draws()
    }

    func putCursor(after word: String, in editor: NSTextView) async {
        editor.setSelectedRange(NSRange(location: NSMaxRange(NSString(string: editor.string).range(of: word)), length: 0))
        await draws()
    }

    func draws() async {
        for _ in 0..<3 {
            await withCheckedContinuation { isIdle in
                let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, false, .max) { _, _ in
                    isIdle.resume()
                }
                CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
                CFRunLoopWakeUp(CFRunLoopGetMain())
            }
        }
    }

    func settle() async {
        await draws()
        try? await Task.sleep(for: .milliseconds(40))
        await draws()
    }

    func waits(upTo limit: Duration = .seconds(10), until isDone: () -> Bool) async -> Bool {
        let end = ContinuousClock.now + limit
        while !isDone(), .now < end { try? await Task.sleep(for: .milliseconds(20)) }
        return isDone()
    }

    func expect(_ text: String, in editor: NSTextView, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        await settle()
        #expect(editor.string == text, "The view has a different text", sourceLocation: sourceLocation)
        #expect(model.tasks[key]?.description == text, "The app has a different text", sourceLocation: sourceLocation)
        await model.flush()
        await settle()
        let saved = try await BoardDisk(root: root).load().tasks[key]?.description
        #expect(saved == text, "The file has a different text", sourceLocation: sourceLocation)
        #expect(editor.string == text, "The view changes after the save", sourceLocation: sourceLocation)
        #expect(model.conflicts.isEmpty, sourceLocation: sourceLocation)
    }

    private var textViews: [NSView] {
        let views: [NSView] = views()
        return views.filter { ($0 as? NSTextField)?.isEditable ?? ($0 as? NSTextView).map { !$0.isFieldEditor } ?? false }
    }

    private var panelViews: [Field: NSView] {
        let fields = textViews
        let scrolls = Set(fields.flatMap(Self.scrollViews))
        let groups = scrolls.map { scroll in fields.filter { Self.scrollViews(around: $0).contains(scroll) } }
        guard let group = groups.first(where: { $0.count == 3 }) else { return [:] }
        let ordered = group.sorted { $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY }
        return Dictionary(uniqueKeysWithValues: zip(Field.allCases, ordered))
    }

    private static func scrollViews(around view: NSView) -> [NSScrollView] {
        sequence(first: view, next: \.superview).compactMap { $0 as? NSScrollView }
    }

    private static func text(of view: NSView) -> String {
        guard let field = view as? NSTextField else { return (view as? NSTextView)?.string ?? "" }
        return field.currentEditor()?.string ?? field.stringValue
    }

    private func views<Kind: NSView>() -> [Kind] {
        var found: [Kind] = []
        var views = window.contentView.map { [$0] } ?? []
        while let view = views.popLast() {
            if let view = view as? Kind { found.append(view) }
            views += view.subviews
        }
        return found
    }
}

extension NSTextView {
    func startLetter(_ letter: String) {
        let end = NSRange(location: letter.utf16.count, length: 0)
        setMarkedText(letter, selectedRange: end, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    func type(_ letter: String) {
        insertText(letter, replacementRange: NSRange(location: NSNotFound, length: 0))
    }
}

nonisolated enum Key: String, CaseIterable, CustomTestStringConvertible {
    case tab, shiftTab, enter, escape

    var testDescription: String { rawValue }

    var characters: String {
        switch self {
        case .tab: "\t"
        case .shiftTab: "\u{19}"
        case .enter: "\r"
        case .escape: "\u{1b}"
        }
    }

    var code: UInt16 {
        switch self {
        case .tab, .shiftTab: 48
        case .enter: 36
        case .escape: 53
        }
    }
}

nonisolated enum EditCommand: String {
    case undo, redo
}

final class HiddenWindow: NSWindow {
    var isOutsideTheScreens: Bool { isVisible && !NSScreen.screens.contains { $0.frame.intersects(frame) } }

    func showOutsideTheScreens() {
        setFrameOrigin(NSPoint(x: -9000, y: -9000))
        guard !NSScreen.screens.contains(where: { $0.frame.intersects(frame) }) else { return }
        super.order(.below, relativeTo: 0)
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {
        if place == .out { super.order(place, relativeTo: otherWin) }
    }

    private(set) var sheetCount = 0
    var openSheet: NSWindow?

    override var attachedSheet: NSWindow? { openSheet ?? super.attachedSheet }

    override func beginSheet(_ sheet: NSWindow, completionHandler: ((NSApplication.ModalResponse) -> Void)? = nil) {
        sheetCount += 1
        openSheet = sheet
    }

    override func orderFrontRegardless() {}

    override func makeKeyAndOrderFront(_ sender: Any?) {}

    override func makeKey() {}

    override func noResponder(for eventSelector: Selector) {}

    override func nextEvent(
        matching mask: NSEvent.EventTypeMask, until expiration: Date?, inMode mode: RunLoop.Mode, dequeue deqFlag: Bool
    ) -> NSEvent? {
        NSApp.nextEvent(matching: mask, until: expiration, inMode: mode, dequeue: deqFlag)
    }
}

struct TaskOnDisk: Equatable {
    let content: Data
    let changed: Date?
}
