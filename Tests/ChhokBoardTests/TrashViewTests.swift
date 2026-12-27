import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import SwiftUI
import Testing

private nonisolated let trashButton = "Move the task to the Trash"
private nonisolated let letter = "কি"
private nonisolated let gone = TaskKey(project: "home", id: "gone")

private nonisolated struct Moves: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let arrows: [Arrow]
    let column: String
    var waits = false
}

private nonisolated enum Arrow: Sendable {
    case up, down, left, right

    var character: Int {
        switch self {
        case .up: NSUpArrowFunctionKey
        case .down: NSDownArrowFunctionKey
        case .left: NSLeftArrowFunctionKey
        case .right: NSRightArrowFunctionKey
        }
    }

    var code: UInt16 {
        switch self {
        case .up: 126
        case .down: 125
        case .left: 123
        case .right: 124
        }
    }
}

private final class FocusChanges {
    private(set) var count = 0

    func watch() {
        withObservationTracking { _ = BoardFocus.shared.card } onChange: {
            MainActor.assumeIsolated {
                self.count += 1
                RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { self.watch() } }
            }
        }
    }
}

extension ViewTests {
    @Suite(.serialized, .timeLimit(.minutes(2))) struct TrashViewTests {
        private let trash = ViewTrash()

        private func waitUntilBusy(_ panel: Panel) async throws {
            try #require(await panel.waits { trash.isBusy }, "The Trash gets no item")
            await panel.settle()
        }

        private func trashedTask(_ id: String) throws -> BoardTask {
            try TaskFile.decode(#require(trash.texts["\(id).md"]), id: id, defaultStatus: "To Do")
        }

        private func oldText(_ field: Field) -> String {
            switch field {
            case .title: "Alpha beta"
            case .tags: "Bug, Design"
            case .description: start
            }
        }

        private func focusCard(_ card: TaskKey, in panel: Panel) async throws {
            panel.window.identifier = NSUserInterfaceItemIdentifier("main")
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: panel.window)
            _ = try await panel.editor(of: BoardField.search)
            for _ in 0..<10 where BoardFocus.shared.card != card { try await panel.press(.tab) }
            try #require(BoardFocus.shared.card == card, "The card does not get the focus")
        }

        @Test("T07-34 A card that the person moves with the keys is the card for the Trash, not the open Task", arguments: [
            Moves(testDescription: "right", arrows: [.right], column: "In Progress"),
            Moves(testDescription: "right, and wait", arrows: [.right], column: "In Progress", waits: true),
            Moves(testDescription: "right and right", arrows: [.right, .right], column: "Done"),
            Moves(testDescription: "right and left", arrows: [.right, .left], column: "To Do"),
            Moves(testDescription: "down", arrows: [.down], column: "To Do"),
            Moves(testDescription: "up", arrows: [.up], column: "To Do"),
        ])
        private func movedCardGoesToTheTrash(_ moves: Moves) async throws {
            let panel = try await Panel(showsBoard: true, trash: trash)
            defer { panel.close() }
            try panel.writeOther()
            try panel.write("t3", order: 3000)
            await panel.model.reload()
            await panel.settle()
            try await focusCard(other, in: panel)
            let before = panel.model.tasks[other]
            let changes = FocusChanges()
            changes.watch()

            for arrow in moves.arrows {
                let character = String(try #require(UnicodeScalar(arrow.character)))
                try await panel.press(character, code: arrow.code, modifiers: [.option, .function, .numericPad])
            }
            if moves.waits { try await Task.sleep(for: .milliseconds(1200)) }
            #expect(panel.model.tasks[other] != before, "The card does not move")
            #expect(panel.model.tasks[other]?.status == moves.column)
            #expect(panel.model.openTask == key)
            #expect(!BoardFocus.shared.isOutsideBoard, "Command-Delete is off")
            #expect(BoardFocus.shared.card == other)
            #expect(changes.count == 0, "During the move the open Task is the one for the Trash")

            let target = TrashCommands.task(focusedCard: BoardFocus.shared.card, in: panel.model)
            #expect(target == other)
            await panel.model.trash(try #require(target))
            await panel.settle()
            #expect(trash.texts.keys.sorted() == ["t2.md"])
            #expect(Set(panel.model.tasks.keys) == [key, TaskKey(project: "home", id: "t3")])
            #expect(panel.model.openTask == key)
            #expect(BoardFocus.shared.card != other)
        }

        @Test("T07-34 Command-Delete takes the card with the focus, then the open Task, and only a Task on the Board",
              arguments: [
                  (other, key, other), (key, key, key), (other, nil, other), (nil, key, key), (nil, nil, nil),
                  (gone, key, key), (gone, nil, nil), (gone, gone, nil), (nil, gone, nil), (other, gone, other),
              ] as [(TaskKey?, TaskKey?, TaskKey?)])
        private func taskOfTheCommand(_ focusedCard: TaskKey?, _ openTask: TaskKey?, _ expected: TaskKey?) async throws {
            let panel = try await Panel(trash: trash)
            defer { panel.close() }
            try panel.writeOther()
            await panel.model.reload()
            try #require(Set(panel.model.tasks.keys) == [key, other])
            panel.model.openTask = openTask
            #expect(TrashCommands.task(focusedCard: focusedCard, in: panel.model) == expected)
        }

        @Test("T07-35 The drag ends only when the dragged card goes to the Trash", arguments: [other, key])
        private func trashDuringADrag(_ trashed: TaskKey) async throws {
            let state = WindowState()
            let panel = try await Panel(showsBoard: true, state: state, trash: trash)
            defer { panel.close() }
            try panel.writeOther()
            await panel.model.reload()
            await panel.settle()
            let place = CardDrag.Place(status: "To Do", y: 10)
            state.drag.card = other
            state.drag.place = place
            await panel.settle()
            #expect(state.drag.card == other)

            await panel.model.trash(trashed)
            await panel.settle()
            #expect(trash.texts.keys.sorted() == ["\(trashed.id).md"])
            #expect(state.drag.card == (trashed == other ? nil : other))
            #expect(state.drag.place == (trashed == other ? nil : place))
        }

        @Test("T07-36 An unfinished letter goes to the Trash with the Task and is there after Undo", arguments: Field.allCases)
        private func letterThenTrash(_ field: Field) async throws {
            let panel = try await Panel(trash: trash)
            defer { panel.close() }
            let editor = try await panel.editor(of: field)
            await panel.putCursor(after: field.word, in: editor)
            editor.startLetter(letter)
            await panel.settle()
            try #require(editor.hasMarkedText())
            try panel.pressButton(trashButton)
            try #require(await panel.waits { panel.model.notice != nil })
            await panel.settle()
            let trashed = try trashedTask("t1")
            for each in Field.allCases {
                let old = oldText(each)
                #expect(each.text(of: trashed) == (each == field ? old.replacing(field.word, with: field.word + letter) : old))
            }

            await panel.model.notice?.undo?()
            await panel.settle()
            try await panel.openEditor()
            let expected = oldText(field).replacing(field.word, with: field.word + letter)
            #expect(panel.model.tasks[key].map(field.text) == expected)
            #expect(panel.text(of: field) == expected)
            #expect(try await panel.fileTasks()[key].map(field.text) == expected)
            #expect(trash.texts.isEmpty)
            #expect(panel.model.openTask == key)
        }

        @Test("T07-37 Typing during a trash that the Trash refuses is not lost without a sign, and works again after it",
              arguments: Field.allCases)
        private func typingDuringARefusedTrash(_ field: Field) async throws {
            let panel = try await Panel(trash: trash)
            defer { panel.close() }
            var editor = try await panel.editor(of: field)
            await panel.putCursor(after: field.word, in: editor)
            trash.hold(thenRefuse: true)
            defer { trash.release() }
            try panel.pressButton(trashButton)
            try await waitUntilBusy(panel)
            try await panel.press("x", code: 7)
            #expect(panel.text(of: field) == panel.model.tasks[key].map(field.text), "The field and the app are different")

            trash.release()
            try #require(await panel.waits { panel.model.notice != nil && !panel.model.hasUnfinishedWork })
            await panel.settle()
            let kept = panel.model.tasks[key].map(field.text)
            #expect(panel.text(of: field) == kept)
            #expect(try await panel.fileTasks()[key].map(field.text) == kept)
            #expect(trash.texts.isEmpty)

            editor = try await panel.editor(of: field)
            await panel.putCursor(after: field.word, in: editor)
            try await panel.press("y", code: 16)
            let expected = kept?.replacing(field.word, with: field.word + "y")
            #expect(panel.text(of: field) == expected)
            #expect(try await panel.savedTasks()[key].map(field.text) == expected)
            #expect(panel.model.tasks[key].map(field.text) == expected)
        }

        @Test("T07-37 The app closes after the trash and keeps an unfinished letter", arguments: [key, other])
        private func quitDuringATrash(_ trashed: TaskKey) async throws {
            _ = try #require(TestApplication.start())
            let delegate = AppDelegate()
            try trash.replaceSystemTrash(below: AppPaths.root)
            defer { ViewTrash.bringBackSystemTrash() }
            let panel = try await Panel(delegate: delegate)
            defer { panel.close() }
            try panel.writeOther()
            await delegate.model.reload()
            let editor = try await panel.editor()
            await panel.putCursor(after: "brown", in: editor)
            editor.startLetter(letter)
            await panel.settle()
            trash.hold()
            defer { trash.release() }
            if trashed == key { try panel.pressButton(trashButton) } else { Task { await delegate.model.trash(other) } }
            try await waitUntilBusy(panel)
            let release = Task {
                try await Task.sleep(for: .milliseconds(300))
                let answers = panel.app.closeAnswers
                trash.release()
                return answers
            }
            #expect(try await panel.quit(delegate), "The app does not close")
            #expect(try await release.value == [], "The app closes before the end of the trash")
            #expect(panel.app.alerts == 0)
            #expect(!delegate.model.hasUnfinishedWork)
            #expect(trash.texts.keys.sorted() == ["\(trashed.id).md"])
            let files = try await panel.fileTasks()
            #expect(Set(files.keys) == [trashed == key ? other : key])
            let task = trashed == key ? try trashedTask("t1") : try #require(files[key])
            #expect(task.description == start.replacing("brown", with: "brown" + letter))
        }
    }
}
