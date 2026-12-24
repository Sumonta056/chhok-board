import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import SwiftUI
import Testing

private nonisolated let key = TaskKey(project: "home", id: "t1")
private nonisolated let other = TaskKey(project: "home", id: "t2")
private nonisolated let start = "First line\n\nThe quick brown fox jumps\n\nLast line\n"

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

    var body: some View {
        RootView()
            .environment(model)
            .environment(WindowState())
            .defaultAppStorage(UserDefaults(suiteName: "ChhokBoardTests-\(UUID().uuidString)") ?? .standard)
    }
}

private final class Panel {
    let model: BoardModel
    let window: NSWindow
    private let root: URL

    init(showsBoard: Bool = false) async throws {
        root = FileManager.default.temporaryDirectory.appending(path: "ChhokBoardTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appending(path: "home"), withIntermediateDirectories: true)
        try Data("---\nname: Home\n---\n".utf8).write(to: root.appending(path: "home/project.md"))
        model = BoardModel(disk: BoardDisk(root: root), saveDelay: .seconds(60), changes: { _ in AsyncStream { _ in } })
        NSApplication.shared.setActivationPolicy(.prohibited)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: showsBoard ? 1400 : 600, height: 900), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        try write(start)
        await model.start()
        try #require(model.tasks[key]?.description == start)
        if showsBoard {
            model.page = .project(key.project)
            model.openTask = key
            window.contentView = NSHostingView(rootView: BoardHost(model: model))
        } else {
            window.contentView = NSHostingView(rootView: PanelHost(model: model).environment(model))
        }
        window.contentView?.layoutSubtreeIfNeeded()
        try #require(await waits { self.editors.first?.string == start })
    }

    func close() {
        window.makeFirstResponder(nil)
        window.contentView = nil
        window.close()
        try? FileManager.default.removeItem(at: root)
    }

    func write(_ text: String, title: String = "Alpha beta", tags: String = "Bug, Design") throws {
        try Data("---\ntitle: \(title)\nstatus: To Do\ntags: [\(tags)]\norder: 1000\n---\n\n\(text)".utf8)
            .write(to: root.appending(path: "home/t1.md"), options: .atomic)
    }

    func editor() async throws -> NSTextView {
        let editor = try #require(editors.first)
        try #require(window.makeFirstResponder(editor))
        await draws()
        return editor
    }

    func tagsEditor() async throws -> NSTextView { try await fieldEditor("Bug") }

    func titleEditor() async throws -> NSTextView { try await fieldEditor("Alpha") }

    func field(_ start: String) throws -> NSTextField {
        let fields: [NSTextField] = views()
        return try #require(fields.first { $0.isEditable && $0.stringValue.contains(start) })
    }

    func moveFocus(to view: NSView) throws {
        try #require(window.makeFirstResponder(view))
    }

    func write(file: String) throws {
        try Data(file.utf8).write(to: root.appending(path: "home/t1.md"), options: .atomic)
    }

    func file() throws -> (content: Data, changed: Date?) {
        let path = root.appending(path: "home/t1.md").path
        return (try Data(contentsOf: URL(filePath: path)), try FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date)
    }

    func writeOther() throws {
        try Data("---\ntitle: Other\nstatus: To Do\norder: 2000\n---\n\nOther text\n".utf8)
            .write(to: root.appending(path: "home/t2.md"), options: .atomic)
    }

    func savedTasks() async throws -> [TaskKey: BoardTask] {
        await settle()
        await model.flush()
        return try await BoardDisk(root: root).load().tasks
    }

    private func fieldEditor(_ start: String) async throws -> NSTextView {
        try moveFocus(to: field(start))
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
        try? await Task.sleep(for: .milliseconds(300))
    }

    func waits(until isDone: () -> Bool) async -> Bool {
        let end = ContinuousClock.now + .seconds(10)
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

    var descriptionEditor: NSTextView? { editors.first }

    private var editors: [NSTextView] { views().filter { !$0.isFieldEditor } }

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

private extension NSTextView {
    func startLetter(_ letter: String) {
        let end = NSRange(location: letter.utf16.count, length: 0)
        setMarkedText(letter, selectedRange: end, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    func type(_ letter: String) {
        insertText(letter, replacementRange: NSRange(location: NSNotFound, length: 0))
    }
}

@Suite(.serialized, .timeLimit(.minutes(2))) struct TypingTests {
    private nonisolated struct Change: CustomTestStringConvertible {
        let testDescription: String
        let text: String
        var tags = "Bug, Design"

        static let all = [
            Change(testDescription: "a line at the end", text: start + "\nAgent line\n"),
            Change(testDescription: "a line at the start", text: "Agent line\n" + start),
            Change(testDescription: "only the Tags", text: start, tags: "Agent, Bug"),
        ]
    }

    @Test("T05-54 In the text view a finished letter replaces only the selected word", arguments: Change.all)
    private func finishedLetter(_ change: Change) async throws {
        let panel = try await Panel()
        defer { panel.close() }
        let editor = try await panel.editor()
        await panel.select("brown", in: editor)
        editor.startLetter("ক")
        await panel.draws()
        try panel.write(change.text, tags: change.tags)
        await panel.model.reload()
        await panel.settle()
        #expect(editor.hasMarkedText(), "The app ends the unfinished letter")
        #expect(editor.string == start.replacing("brown", with: "ক"), "The app changes the view while a letter is not finished")
        #expect(panel.model.tasks[key]?.description == change.text, "The unfinished letter goes to the app")
        editor.type("কি")
        try await panel.expect(change.text.replacing("brown", with: "কি"), in: editor)
    }

    @Test("T05-55 In the text view a cancelled letter brings the selected word back", arguments: [nil] + Change.all)
    private func cancelledLetter(_ change: Change?) async throws {
        let panel = try await Panel()
        defer { panel.close() }
        let editor = try await panel.editor()
        await panel.select("brown", in: editor)
        editor.startLetter("ক")
        await panel.draws()
        if let change {
            try panel.write(change.text, tags: change.tags)
            await panel.model.reload()
            await panel.settle()
        }
        editor.startLetter("")
        try await panel.expect(change?.text ?? start, in: editor)
    }

    @Test("T05-56 In the text view a letter that comes before the change of an Agent shows keeps that change")
    func letterBeforeTheChangeShows() async throws {
        let panel = try await Panel()
        defer { panel.close() }
        let editor = try await panel.editor()
        await panel.putCursor(after: "brown", in: editor)
        let text = start.replacing("First", with: "Agent first")
        panel.model.setDescription(text, for: key)
        try #require(editor.string == start, "The view already has the change")
        editor.type("s")
        try await panel.expect(text.replacing("brown", with: "browns"), in: editor)
    }

    @Test("T05-57 In the text view Undo works after the person leaves the field and comes back")
    func undoAfterLeaving() async throws {
        let panel = try await Panel()
        defer { panel.close() }
        FieldUndo.shared.start()
        let editor = try await panel.editor()
        await panel.putCursor(after: "brown", in: editor)
        editor.type("s")
        await panel.draws()
        await panel.model.flush()
        try #require(panel.window.makeFirstResponder(nil))
        await panel.settle()
        _ = try await panel.editor()
        let undo = try #require(editor.undoManager)
        try #require(undo.canUndo, "Leaving the field clears Undo")
        undo.undo()
        try await panel.expect(start, in: editor)
    }

    @Test("T05-57 Undo of the Description works after the person types a space at the end of the Tags and comes back")
    func undoAfterASpaceInTheTags() async throws {
        let panel = try await Panel()
        defer { panel.close() }
        FieldUndo.shared.start()
        let editor = try await panel.editor()
        await panel.putCursor(after: "brown", in: editor)
        editor.type("s")
        await panel.draws()
        let tags = try await panel.tagsEditor()
        await panel.putCursor(after: "Design", in: tags)
        tags.type(" ")
        await panel.draws()
        _ = try await panel.editor()
        let undo = try #require(editor.undoManager)
        try #require(undo.canUndo, "Leaving the Tags clears the Undo of the Description")
        undo.undo()
        try await panel.expect(start, in: editor)
        #expect(panel.model.tasks[key]?.tags == ["Bug", "Design"])
    }

    private nonisolated enum Field: String, CaseIterable, CustomTestStringConvertible {
        case title, tags, description

        var testDescription: String { rawValue }
    }

    private nonisolated enum Moment: String, CaseIterable, CustomTestStringConvertible {
        case changeFirst, focusFirst, focusTwice

        var testDescription: String { rawValue }
    }

    @Test("T05-58 Each field shows its own text when an Agent changes the task while the focus moves", arguments: [
        (Field.title, Field.description), (.description, .title), (.title, .tags), (.tags, .description),
    ], Moment.allCases)
    private func focusMoves(_ fields: (from: Field, to: Field), _ moment: Moment) async throws {
        let panel = try await Panel()
        defer { panel.close() }
        let title = try panel.field("Alpha")
        let tags = try panel.field("Bug")
        let description = try #require(panel.descriptionEditor)
        func move(to field: Field) throws {
            switch field {
            case .title: try panel.moveFocus(to: title)
            case .tags: try panel.moveFocus(to: tags)
            case .description: try panel.moveFocus(to: description)
            }
        }
        func change(_ word: String) {
            panel.model.edit(key) {
                $0.title = "\(word) title"
                $0.tags = [word, "Tag"]
                $0.description = "\(word) description\n"
            }
        }
        try move(to: fields.from)
        await panel.draws()
        if moment == .changeFirst { change("Agent") }
        try move(to: fields.to)
        if moment != .changeFirst { change("Agent") }
        if moment == .focusTwice {
            await Task.yield()
            change("Second")
            try move(to: fields.from)
        }
        let word = moment == .focusTwice ? "Second" : "Agent"
        let task = try #require(panel.model.tasks[key])
        await panel.settle()
        for _ in 0..<2 {
            #expect(title.stringValue == "\(word) title")
            #expect(tags.stringValue == "\(word), Tag")
            #expect(description.string == "\(word) description\n")
            #expect(panel.model.tasks[key] == task, "A field writes a text in the app")
            try #require(panel.window.makeFirstResponder(nil))
            await panel.settle()
        }
        let saved = try await panel.savedTasks()[key]
        #expect(saved?.title == "\(word) title")
        #expect(saved?.tags == [word, "Tag"])
        #expect(saved?.description == "\(word) description\n")
    }

    @Test("T05-59 Undo after pasted text with Windows line ends brings the first text back", arguments: [false, true])
    func undoAfterPastedText(_ leavesTheField: Bool) async throws {
        let panel = try await Panel()
        defer { panel.close() }
        FieldUndo.shared.start()
        let editor = try await panel.editor()
        await panel.putCursor(after: "First", in: editor)
        editor.type(" a\r\nb\r\nc")
        await panel.draws()
        await panel.putCursor(after: "jumps", in: editor)
        editor.type("s")
        await panel.draws()
        let typed = "First a\nb\nc line\n\nThe quick brown fox jumpss\n\nLast line\n"
        try #require(panel.model.tasks[key]?.description == typed)
        if leavesTheField {
            try panel.moveFocus(to: panel.field("Alpha"))
            await panel.draws()
            _ = try await panel.editor()
        }
        let undo = try #require(editor.undoManager)
        #expect(undo.canUndo, "Undo does not work")
        for _ in 0..<5 where undo.canUndo { undo.undo() }
        try await panel.expect(start, in: editor)
    }

    @Test("T05-59 Undo after pasted text with Windows line ends removes only text that the person typed")
    func undoKeepsOtherText() async throws {
        let panel = try await Panel()
        defer { panel.close() }
        FieldUndo.shared.start()
        let editor = try await panel.editor()
        await panel.putCursor(after: "First", in: editor)
        editor.type(" a\r\nb\r\nc")
        await panel.draws()
        await panel.putCursor(after: "jumps", in: editor)
        editor.type("s")
        await panel.draws()
        try panel.moveFocus(to: panel.field("Alpha"))
        await panel.draws()
        _ = try await panel.editor()
        let undo = try #require(editor.undoManager)
        for _ in 0..<5 where undo.canUndo { undo.undo() }
        await panel.settle()
        let text = editor.string.replacing("\r\n", with: "\n")
        #expect(text.replacing("First a\nb\nc line", with: "First line").replacing("jumpss", with: "jumps") == start)
        #expect(panel.model.tasks[key]?.description == text)
    }

    @Test("T05-59 Undo of the Description works while the Title has the focus")
    func undoFromTheTitle() async throws {
        let panel = try await Panel()
        defer { panel.close() }
        FieldUndo.shared.start()
        let editor = try await panel.editor()
        await panel.putCursor(after: "brown", in: editor)
        editor.type("s")
        await panel.draws()
        _ = try await panel.titleEditor()
        let undo = try #require(editor.undoManager)
        try #require(undo.canUndo)
        undo.undo()
        try await panel.expect(start, in: editor)
        #expect(panel.model.tasks[key]?.title == "Alpha beta")
    }

    @Test(
        "T05-60 An unfinished letter is saved in its own task when another task opens or the panel closes",
        arguments: [(Field.title, false), (.title, true), (.description, false), (.description, true)], [other, nil]
    )
    private func letterStaysInItsTask(_ letter: (field: Field, afterAnAgent: Bool), _ next: TaskKey?) async throws {
        try await leaveTask(to: next, withLetterIn: letter.field, afterAnAgent: letter.afterAnAgent)
    }

    @Test(
        "T05-61 An unfinished letter in the Tags is saved in its own task when another task opens or the panel closes",
        arguments: [false, true], [other, nil]
    )
    func tagLetterStaysInItsTask(_ afterAnAgent: Bool, _ next: TaskKey?) async throws {
        try await leaveTask(to: next, withLetterIn: .tags, afterAnAgent: afterAnAgent)
    }

    private func leaveTask(to next: TaskKey?, withLetterIn field: Field, afterAnAgent: Bool) async throws {
        let panel = try await Panel(showsBoard: true)
        defer { panel.close() }
        try panel.writeOther()
        await panel.model.reload()
        let before = try #require(panel.model.tasks[other])
        let (editor, word) = switch field {
        case .title: (try await panel.titleEditor(), "Alpha")
        case .tags: (try await panel.tagsEditor(), "Design")
        case .description: (try await panel.editor(), "brown")
        }
        await panel.putCursor(after: word, in: editor)
        editor.startLetter("কি")
        await panel.draws()
        var task = try #require(panel.model.tasks[key])
        if afterAnAgent {
            try panel.write(start + "Agent line\n", title: "Alpha beta by Agent", tags: "Agent, Bug, Design")
            await panel.model.reload()
            await panel.draws()
            task = try #require(panel.model.tasks[key])
            try #require(task.title == "Alpha beta by Agent")
        }
        try #require(editor.hasMarkedText())

        panel.model.openTask = next
        await panel.settle()
        #expect(panel.descriptionEditor?.string == next.map { _ in "Other text\n" }, "The panel is not correct")
        #expect(panel.model.openTask == next)
        let saved = try await panel.savedTasks()
        #expect(saved[key]?.title == (field == .title ? task.title.replacing(word, with: word + "কি") : task.title))
        #expect(saved[key]?.tags == (field == .tags ? task.tags.map { $0 == word ? word + "কি" : $0 } : task.tags))
        #expect(saved[key]?.description == (field == .description ? task.description.replacing(word, with: word + "কি") : task.description))
        #expect(saved[other] == before, "The other task has a change")
        #expect(panel.model.conflicts.isEmpty)
    }

    @Test("T05-61 An unfinished letter in the Description is saved when the person goes to another field", arguments: [Field.title, .tags], [false, true])
    private func letterStaysWhenTheFocusMoves(to field: Field, afterAnAgent: Bool) async throws {
        let panel = try await Panel()
        defer { panel.close() }
        let editor = try await panel.editor()
        await panel.putCursor(after: "brown", in: editor)
        editor.startLetter("কি")
        await panel.draws()
        let text = afterAnAgent ? start + "Agent line\n" : start
        if afterAnAgent {
            try panel.write(text)
            await panel.model.reload()
            await panel.draws()
        }
        try #require(editor.hasMarkedText())
        try panel.moveFocus(to: panel.field(field == .title ? "Alpha" : "Bug"))
        try await panel.expect(text.replacing("brown", with: "brownকি"), in: editor)
        #expect(panel.model.tasks[key]?.title == "Alpha beta")
        #expect(panel.model.tasks[key]?.tags == ["Bug", "Design"])
    }

    @Test("T05-61 A task that the person only looks at is not written when the panel closes", arguments: [nil] + Field.allCases, [other, nil])
    private func onlyLooking(at field: Field?, _ next: TaskKey?) async throws {
        let panel = try await Panel(showsBoard: true)
        defer { panel.close() }
        try panel.writeOther()
        try panel.write(file: "---\ntags: [Bug, bug]\ntitle: \"Alpha  beta \"\nstatus: To Do\n---\nFirst\r\n\r\nLast  ")
        await panel.model.reload()
        await panel.draws()
        let before = try panel.file()
        let tasks = panel.model.tasks
        switch field {
        case .title: _ = try await panel.titleEditor()
        case .tags: _ = try await panel.tagsEditor()
        case .description: _ = try await panel.editor()
        case nil: break
        }
        panel.model.openTask = next
        await panel.settle()
        #expect(!panel.model.hasUnsavedEdits, "The app has a change that the person did not make")
        #expect(panel.model.tasks == tasks)
        await panel.model.flush()
        let after = try panel.file()
        #expect(after.content == before.content)
        #expect(after.changed == before.changed, "The app writes the file again")
    }
}
