import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import Testing

private nonisolated enum DeleteKey: String, CaseIterable, CustomTestStringConvertible {
    case commandDelete, delete

    var testDescription: String { rawValue }
    var modifiers: NSEvent.ModifierFlags { self == .commandDelete ? .command : [] }
}

private final class TrashCommand: NSObject {
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
    }

    @objc func run() {
        action()
    }
}

private extension Panel {
    func becomesKey() async {
        window.identifier = NSUserInterfaceItemIdentifier("main")
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        await settle()
    }

    func trashMenu() -> NSMenu {
        let menu = NSMenu(title: "File")
        menu.autoenablesItems = false
        let task = TrashCommands.task(focusedCard: BoardFocus.shared.card, in: model)
        let command = TrashCommand { [model] in task.map(model.finishLetterAndTrash) }
        let item = NSMenuItem(title: "Move to Trash", action: #selector(TrashCommand.run), keyEquivalent: "\u{7f}")
        item.target = command
        item.representedObject = command
        item.isEnabled = !BoardFocus.shared.isOutsideBoard && task != nil
        menu.addItem(item)
        return menu
    }

    func press(_ key: DeleteKey) async throws {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = try #require(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: key.modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: "\u{7f}",
                charactersIgnoringModifiers: "\u{7f}", isARepeat: false, keyCode: 51
            ))
            app.sentEvent = event
            defer { app.sentEvent = nil }
            if type == .keyDown, key == .commandDelete {
                if window.performKeyEquivalent(with: event) { continue }
                if trashMenu().performKeyEquivalent(with: event) { continue }
            }
            window.sendEvent(event)
        }
        await settle()
    }

    func clickOnTheBoard() async throws {
        try #require(window.isOutsideTheScreens)
        let content = try #require(window.contentView)
        let place = NSPoint(x: content.bounds.midX - 100, y: 60)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            app.sendEvent(try event(type, at: window.convertPoint(toScreen: place), count: 1))
        }
        await settle()
        try #require(!(window.firstResponder is NSText), "The click gives the cursor to a field")
        try #require(model.openTask == ChhokBoardTests.key, "The click is not on an empty place")
    }

    func lock(_ field: Field) async throws {
        let editor = try await editor(of: field)
        await putCursor(after: field.word, in: editor)
        editor.type("X")
        await settle()
        try write("Theirs\n", title: "Theirs", tags: "Theirs")
        await model.flush()
        await settle()
        let locked: TaskField = field == .title ? .title : field == .tags ? .tags : .description
        try #require(model.conflicts[ChhokBoardTests.key]?.fields == [locked])
        try #require(focusedField == nil && !(window.firstResponder is NSText), "The locked field keeps the cursor")
    }
}

extension ViewTests {
    @Suite(.serialized, .timeLimit(.minutes(2))) struct TrashAfterLockTests {
        private let trash = ViewTrash()

        private func openPanel() async throws -> Panel {
            let panel = try await Panel(showsBoard: true, trash: trash)
            panel.window.showOutsideTheScreens()
            panel.window.makeFirstResponder(nil)
            await panel.becomesKey()
            try await panel.clickOnTheBoard()
            return panel
        }

        private func expectNoTrash(_ panel: Panel, after action: () async throws -> Void) async throws {
            let task = panel.model.tasks[key], files = try panel.files(), conflicts = panel.model.conflicts
            let texts = Field.allCases.map(panel.text)
            try await action()
            try await Task.sleep(for: .milliseconds(200))
            #expect(trash.texts.isEmpty, "The Task goes to the Trash")
            #expect(panel.model.tasks[key] == task)
            #expect(try panel.files() == files)
            #expect(panel.model.conflicts == conflicts)
            #expect(Field.allCases.map(panel.text) == texts)
            #expect(panel.model.openTask == key)
            #expect(panel.model.notice == nil)
        }

        private func expectTrash(_ panel: Panel, of id: String = "t1") async throws {
            try await panel.press(DeleteKey.commandDelete)
            #expect(await panel.waits { !trash.texts.isEmpty }, "Command-Delete stays off")
            await panel.settle()
            #expect(trash.texts.keys.sorted() == ["\(id).md"])
            #expect(panel.model.tasks[TaskKey(project: "home", id: id)] == nil)
        }

        @Test("T10-81 Command-Delete and Delete do not move the Task to the Trash after a conflict took the cursor, and Command-Delete works after a click on the board",
              arguments: Field.allCases, DeleteKey.allCases)
        private func deleteAfterTheLock(_ field: Field, _ press: DeleteKey) async throws {
            let panel = try await openPanel()
            defer { panel.close() }
            try await panel.lock(field)
            try await expectNoTrash(panel) {
                try await panel.press(press)
                try await panel.press(press)
            }
            guard trash.texts.isEmpty else { return }
            try await panel.clickOnTheBoard()
            try await expectTrash(panel)
        }

        @Test("T10-81 Command-Delete and Delete do not move the Task to the Trash after a conflict took the cursor out of the Due Date or the Reminder",
              arguments: DuePart.allCases, DeleteKey.allCases)
        private func deleteAfterALockedDue(_ part: DuePart, _ press: DeleteKey) async throws {
            let panel = try await openPanel()
            defer { panel.close() }
            try await panel.addDueDate()
            try await panel.lock(part)
            try #require(panel.window.firstResponder === panel.window, "The locked field keeps the cursor")
            try await expectNoTrash(panel) {
                try await panel.press(press)
                try await panel.press(press)
            }
            guard trash.texts.isEmpty else { return }
            try await panel.clickOnTheBoard()
            try await expectTrash(panel)
        }

        @Test("T10-81 The answer to the conflict does not bring Command-Delete back, but the click after it does", arguments: Field.allCases)
        func deleteAfterTheAnswer(_ field: Field) async throws {
            let panel = try await openPanel()
            defer { panel.close() }
            try await panel.lock(field)
            let conflict = try #require(panel.model.conflicts[key])
            await panel.model.resolve(key, choosing: Dictionary(uniqueKeysWithValues: conflict.fields.map { ($0, .mine) }))
            await panel.settle()
            try #require(panel.model.conflicts.isEmpty)
            try await expectNoTrash(panel) { try await panel.press(DeleteKey.commandDelete) }
            guard trash.texts.isEmpty else { return }
            try await panel.clickOnTheBoard()
            try await expectTrash(panel)
        }

        @Test("T10-81 Command-Delete stays off when the person goes to a different app and comes back", arguments: Field.allCases)
        func deleteAfterADifferentApp(_ field: Field) async throws {
            let panel = try await openPanel()
            defer { panel.close() }
            try await panel.lock(field)
            await panel.becomesKey()
            try await expectNoTrash(panel) { try await panel.press(DeleteKey.commandDelete) }
        }

        @Test("T10-81 Command-Delete moves the card that gets the focus after the lock", arguments: Field.allCases)
        func deleteWithAFocusedCard(_ field: Field) async throws {
            let panel = try await openPanel()
            defer { panel.close() }
            try panel.writeOther()
            await panel.model.reload()
            await panel.settle()
            try await panel.lock(field)
            _ = try await panel.editor(of: BoardField.search)
            for _ in 0..<10 where BoardFocus.shared.card != other { try await panel.press(Key.tab) }
            try #require(BoardFocus.shared.card == other, "The card does not get the focus")
            try await expectTrash(panel, of: "t2")
            #expect(panel.model.tasks[key] != nil)
        }

        @Test("T10-81 Command-Delete stays on when the conflict takes the cursor out of no field")
        func deleteWithoutACursor() async throws {
            let panel = try await openPanel()
            defer { panel.close() }
            panel.model.edit(key) { $0.description = "Mine\n" }
            try panel.write("Theirs\n")
            await panel.model.flush()
            await panel.settle()
            try #require(panel.model.conflicts[key]?.fields == [.description])
            try await expectTrash(panel)
        }
    }
}
