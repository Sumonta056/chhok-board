import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import SwiftUI
import Testing

private nonisolated let key = TaskKey(project: "home", id: "t1")
private nonisolated let start = "First line\n\nThe quick brown fox jumps\n\nLast line\n"

private struct PanelHost: View {
    let model: BoardModel

    var body: some View {
        if let task = model.tasks[key] {
            TaskPanel(key: key, task: task)
        }
    }
}

private final class Panel {
    let model: BoardModel
    let window: NSWindow
    private let root: URL

    init() async throws {
        root = FileManager.default.temporaryDirectory.appending(path: "ChhokBoardTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appending(path: "home"), withIntermediateDirectories: true)
        try Data("---\nname: Home\n---\n".utf8).write(to: root.appending(path: "home/project.md"))
        model = BoardModel(disk: BoardDisk(root: root), saveDelay: .seconds(60), changes: { _ in AsyncStream { _ in } })
        NSApplication.shared.setActivationPolicy(.prohibited)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 900), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        try write(start)
        await model.start()
        try #require(model.tasks[key]?.description == start)
        window.contentView = NSHostingView(rootView: PanelHost(model: model).environment(model))
        window.contentView?.layoutSubtreeIfNeeded()
        try #require(await waits { self.editors.first?.string == start })
    }

    func close() {
        window.makeFirstResponder(nil)
        window.contentView = nil
        window.close()
        try? FileManager.default.removeItem(at: root)
    }

    func write(_ text: String, tags: String = "Bug, Design") throws {
        try Data("---\ntitle: Alpha beta\nstatus: To Do\ntags: [\(tags)]\norder: 1000\n---\n\n\(text)".utf8)
            .write(to: root.appending(path: "home/t1.md"), options: .atomic)
    }

    func editor() async throws -> NSTextView {
        let editor = try #require(editors.first)
        try #require(window.makeFirstResponder(editor))
        await settle()
        return editor
    }

    func tagsEditor() async throws -> NSTextView {
        let fields: [NSTextField] = views()
        let field = try #require(fields.first { $0.stringValue.hasPrefix("Bug") })
        try #require(window.makeFirstResponder(field))
        await settle()
        return try #require(window.firstResponder as? NSTextView)
    }

    func select(_ word: String, in editor: NSTextView) async {
        editor.setSelectedRange(NSString(string: editor.string).range(of: word))
        await settle()
    }

    func putCursor(after word: String, in editor: NSTextView) async {
        editor.setSelectedRange(NSRange(location: NSMaxRange(NSString(string: editor.string).range(of: word)), length: 0))
        await settle()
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
        await panel.settle()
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
        await panel.settle()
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
        await panel.settle()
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
        await panel.settle()
        let tags = try await panel.tagsEditor()
        await panel.putCursor(after: "Design", in: tags)
        tags.type(" ")
        await panel.settle()
        _ = try await panel.editor()
        let undo = try #require(editor.undoManager)
        try #require(undo.canUndo, "Leaving the Tags clears the Undo of the Description")
        undo.undo()
        try await panel.expect(start, in: editor)
        #expect(panel.model.tasks[key]?.tags == ["Bug", "Design"])
    }
}
