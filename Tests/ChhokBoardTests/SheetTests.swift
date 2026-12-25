import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import SwiftUI
import Testing

extension ViewTests {
    @Suite(.serialized, .timeLimit(.minutes(2))) struct SheetTests {
        private nonisolated enum SettingsField: Int, CaseIterable, CustomTestStringConvertible {
            case project, status, newStatus

            var testDescription: String { ["project name", "status name", "new status"][rawValue] }
            var start: String { ["Home", "To Do", ""][rawValue] }
        }

        private nonisolated enum AgentChange: String, CaseIterable, CustomTestStringConvertible {
            case movesTheTasks, removesTheTasks, renamesTheStatus, removesTheStatus

            var testDescription: String { rawValue }
        }

        private func show(_ sheet: some View, in panel: Panel, _ state: WindowState = WindowState()) async {
            panel.window.contentView = NSHostingView(rootView: sheet.environment(panel.model).environment(state))
            panel.window.contentView?.layoutSubtreeIfNeeded()
            await panel.settle()
        }

        private func fields(in view: NSView?) -> [NSTextField] {
            guard let view else { return [] }
            return [view as? NSTextField].compactMap(\.self).filter(\.isEditable) + view.subviews.flatMap(fields)
        }

        private func field(_ text: String, in panel: Panel) throws -> NSTextField {
            try #require(fields(in: panel.window.contentView).first { $0.stringValue == text }, "The sheet does not have this field")
        }

        private func editor(of field: NSTextField, in panel: Panel) async throws -> NSTextView {
            if (panel.window.firstResponder as? NSTextView)?.delegate !== field { try panel.moveFocus(to: field) }
            await panel.draws()
            return try #require(panel.window.firstResponder as? NSTextView)
        }

        private func type(_ text: String, in editor: NSTextView, of panel: Panel, _ commands: [EditCommand]) async throws -> String {
            editor.selectAll(nil)
            editor.type(text)
            await panel.settle()
            try #require(editor.string == text)
            let changes = TextChanges(of: editor)
            for command in commands {
                #expect(await panel.chooseInEditMenu(command), "The command is not available")
                changes.texts = []
                NotificationCenter.default.post(name: command.isDone, object: editor.undoManager)
                #expect(changes.texts == [editor.string], "The field does not get its text at the end of the command")
            }
            return editor.string
        }

        private func projectFile(in panel: Panel) throws -> String {
            String(decoding: try #require(try panel.files()["project.md"]).content, as: UTF8.self)
        }

        @Test("T09-71 After Undo and Redo in the project settings, the app saves the text that the field shows",
              arguments: SettingsField.allCases, [[EditCommand.undo], [.undo, .redo]])
        private func settings(_ place: SettingsField, _ commands: [EditCommand]) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            await show(ProjectSettingsSheet(id: key.project), in: panel)
            let before = try projectFile(in: panel)
            let field = try field(place.start, in: panel)
            let shown = try await type("Garden", in: editor(of: field, in: panel), of: panel, commands)
            #expect(shown == (commands.count == 1 ? place.start : "Garden"))
            try panel.moveFocus(to: self.field("In Progress", in: panel))
            await panel.settle()

            let project = try #require(panel.model.projects.first)
            let names = [project.name] + project.statuses.map(\.name)
            if commands.count == 1 {
                #expect(names == ["Home", "To Do", "In Progress", "Done"])
                #expect(try projectFile(in: panel) == before, "The app writes the file of the project")
            } else {
                let isSaved = await panel.waits { (try? projectFile(in: panel).contains("Garden")) == true }
                #expect(isSaved, "The app does not save the text")
            }
            #expect(panel.model.actionError == nil)
        }

        @Test("T09-71 After Undo and Redo in the search field and in the field for a new task, the app has the text that the field shows",
              arguments: BoardField.allCases, [[EditCommand.undo], [.undo, .redo]])
        private func board(_ place: BoardField, _ commands: [EditCommand]) async throws {
            let panel = try await Panel(showsBoard: true)
            defer { panel.close() }
            if place == .newTask { panel.model.startQuickAdd(to: "In Progress", in: key.project) }
            await panel.settle()
            let before = try panel.files()
            let shown = try await type("Garden", in: panel.editor(of: place), of: panel, commands)
            #expect(shown == (commands.count == 1 ? "" : "Garden"))
            func text() -> String? { place == .search ? panel.model.filter.search : panel.model.quickAdd?.title }
            #expect(text() == shown)
            try panel.moveFocus(to: panel.view(of: .title))
            await panel.settle()
            #expect(text() == shown)
            #expect(try panel.text(of: place) == shown)
            #expect(try panel.files() == before)
        }

        @Test("T09-71 After Undo and Redo in the name of a new project, Create uses the text that the field shows",
              arguments: [[EditCommand.undo], [.undo, .redo]])
        private func newProject(_ commands: [EditCommand]) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            await show(NewProjectSheet(), in: panel)
            let field = try field("", in: panel)
            let shown = try await type("Garden", in: editor(of: field, in: panel), of: panel, commands)
            #expect(shown == (commands.count == 1 ? "" : "Garden"))
            panel.app.setAccessibility(true)
            defer { panel.app.setAccessibility(false) }
            #expect(await panel.waits { panel.isEnabled(button: "Create") == (commands.count == 2) })
            #expect(panel.press(button: "Create") == (commands.count == 2))
            if commands.count == 1 {
                await panel.settle()
                #expect(panel.model.projects.map(\.name) == ["Home"], "The app creates a project with a text that does not show")
            } else {
                #expect(await panel.waits { panel.model.projects.map(\.name).contains("Garden") }, "The app does not create the project")
            }
        }

        @Test("T09-72 The question about the tasks of a status closes when an Agent takes its tasks or the status away",
              arguments: AgentChange.allCases)
        private func questionCloses(_ change: AgentChange) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            let state = try await question(in: panel)
            try panel.write(start.replacing("First", with: "Agent first"))
            await panel.model.reload()
            await panel.settle()
            #expect(state.statusRemoval.question != nil, "The question closes while the status has tasks")

            let project = try projectFile(in: panel)
            switch change {
            case .movesTheTasks:
                for id in ["t1", "t2"] { try panel.write(file: "---\ntitle: Agent\nstatus: Done\n---\n", to: "\(id).md") }
            case .removesTheTasks:
                for id in ["t1", "t2"] { try panel.remove("\(id).md") }
            case .renamesTheStatus, .removesTheStatus:
                let first = change == .renamesTheStatus ? "  - Later | blue\n" : ""
                try panel.write(
                    file: "---\nname: Home\nstatuses:\n\(first)  - In Progress | amber\n  - Done | green | closed\n---\n", to: "project.md"
                )
                #expect(try projectFile(in: panel) != project)
            }
            let files = try panel.files()
            await panel.model.reload()
            await panel.settle()
            #expect(state.statusRemoval.question == nil, "The question stays")
            #expect(state.statusRemoval.isFree)
            #expect(try panel.files() == files, "The app writes a file")
        }

        @Test("T09-72 The question stays while one task has the status")
        func questionStays() async throws {
            let panel = try await Panel()
            defer { panel.close() }
            let state = try await question(in: panel)
            try panel.write(file: "---\ntitle: Agent\nstatus: Done\n---\n", to: "t2.md")
            await panel.model.reload()
            await panel.settle()
            #expect(panel.model.taskCount(of: "To Do", in: key.project) == 1)
            #expect(state.statusRemoval.question != nil)
        }

        @Test("T09-73 Undo in the project name keeps the name that an Agent wrote, with and without earlier typing", arguments: [false, true])
        func undoAfterAnAgent(_ isTypedBefore: Bool) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            await show(ProjectSettingsSheet(id: key.project), in: panel)
            let name = try field("Home", in: panel)
            if isTypedBefore {
                _ = try await type("Garden", in: editor(of: name, in: panel), of: panel, [])
                try panel.moveFocus(to: field("In Progress", in: panel))
                try #require(await panel.waits { (try? projectFile(in: panel).contains("name: Garden\n")) == true })
                await panel.settle()
            }
            let editor = try await editor(of: name, in: panel)
            try panel.write(file: "---\nname: Agent name\n---\n", to: "project.md")
            await panel.model.reload()
            await panel.settle()
            try #require(editor.string == "Agent name", "The change of the Agent does not show")
            for _ in 0..<3 { _ = await panel.chooseInEditMenu(.undo) }
            #expect(editor.string == "Agent name", "Undo removes the change of the Agent")
            try panel.moveFocus(to: field("In Progress", in: panel))
            await panel.settle()
            await panel.settle()

            #expect(name.stringValue == "Agent name")
            #expect(panel.model.projects.first?.name == "Agent name")
            #expect(try projectFile(in: panel) == "---\nname: Agent name\n---\n", "The app writes the file of the project")
        }

        @Test("T09-74 The app asks about the open task with a broken file when it is the only one in the status")
        func questionForABrokenTask() async throws {
            let panel = try await Panel()
            defer { panel.close() }
            panel.model.page = .project(key.project)
            panel.model.openTask = key
            try panel.write(file: "---\ntitle: Alpha beta\nstatus: To Do\n<<<<<<< HEAD\n---\n")
            await panel.model.reload()
            try #require(panel.model.taskCount(of: "To Do", in: key.project) == 1)
            let state = WindowState()
            await show(ProjectSettingsSheet(id: key.project), in: panel, state)
            let before = try panel.files()
            panel.app.setAccessibility(true)
            defer { panel.app.setAccessibility(false) }
            #expect(await panel.waits { panel.isEnabled(button: "Remove To Do") == true })
            #expect(panel.press(button: "Remove To Do"))
            #expect(await panel.waits { state.statusRemoval.isFree || state.statusRemoval.question != nil })
            #expect(state.statusRemoval.question.map(panel.model.statusName) == "To Do", "The app does not ask")
            #expect(try panel.files() == before, "The app writes a file")
        }

        @Test("T09-75 The icon picker closes when an Agent removes its project, and does not open for a different project", arguments: [false, true])
        func iconPicker(_ hasOtherProject: Bool) async throws {
            let panel = try await Panel(showsBoard: true)
            defer { panel.close() }
            if hasOtherProject { try panel.writeProject("work", name: "Work") }
            await panel.model.reload()
            await panel.settle()
            try #require(!panel.window.isVisible, "The picker would show on the screen")
            panel.state.showsIconPicker = true
            await panel.settle()
            try #require(panel.state.showsIconPicker)

            try panel.removeProject()
            await panel.model.reload()
            await panel.settle()
            try #require(panel.model.projects.map(\.name) == (hasOtherProject ? ["Work"] : []))
            #expect(!panel.state.showsIconPicker, "The picker stays open")
            if !hasOtherProject {
                await panel.model.addProject(named: "New", icon: "board", repository: nil)
                await panel.settle()
                try #require(panel.model.projects.map(\.name) == ["New"])
            }
            #expect(!panel.state.showsIconPicker, "The picker opens for a different project")
        }

        private func question(in panel: Panel) async throws -> WindowState {
            try panel.writeOther()
            await panel.model.reload()
            let state = WindowState()
            await show(ProjectSettingsSheet(id: key.project), in: panel, state)
            let isStarted = state.statusRemoval.start(panel.model.statusID(of: "To Do", in: key.project))
            try #require(isStarted)
            state.statusRemoval.finishCheck(asks: true)
            await panel.settle()
            try #require(state.statusRemoval.question != nil)
            return state
        }
    }
}

private extension EditCommand {
    var isDone: Notification.Name { self == .undo ? .NSUndoManagerDidUndoChange : .NSUndoManagerDidRedoChange }
}

private final class TextChanges: NSObject {
    var texts: [String] = []

    init(of editor: NSTextView) {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(change), name: NSText.didChangeNotification, object: editor)
    }

    @objc private func change(_ notification: Notification) {
        if let editor = notification.object as? NSTextView { texts.append(editor.string) }
    }
}
