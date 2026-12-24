import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import Testing

private nonisolated let rows = (1...60).map { "Row \($0) of the text\n" }.joined()

extension ViewTests {
    @Suite(.serialized, .timeLimit(.minutes(2))) struct PanelFieldTests {
        private nonisolated enum Leaving: String, CaseIterable, CustomTestStringConvertible {
            case focusMoves, panelCloses, otherTaskOpens

            var testDescription: String { rawValue }
        }

        private func coveredPanel(_ boardField: BoardField, below field: Field, typed: String = "") async throws -> (panel: Panel, editor: NSTextView) {
            let panel = try await Panel(showsBoard: true, width: 1020, text: rows)
            try panel.writeOther()
            await panel.model.reload()
            if boardField == .newTask { panel.model.startQuickAdd(to: "In Progress", in: key.project) }
            await panel.settle()
            if !typed.isEmpty { try await panel.editor(of: boardField).type(typed) }
            await panel.settle()
            try await panel.scroll(field, over: boardField)
            return (panel, try await panel.editor(of: boardField))
        }

        private func modelText(_ field: BoardField, in panel: Panel) -> String? {
            field == .search ? panel.model.filter.search : panel.model.quickAdd?.title
        }

        @Test(
            "T05-62 Only the search field or the field for a new task gets the letters when it is below the scrolled panel",
            arguments: BoardField.allCases, [Field.title, .description]
        )
        private func typingBelowThePanel(_ boardField: BoardField, _ field: Field) async throws {
            let (panel, editor) = try await coveredPanel(boardField, below: field)
            defer { panel.close() }
            let before = try panel.file()
            let task = panel.model.tasks[key]
            for text in ["B", "Bu", "Buy"] {
                editor.type(String(text.suffix(1)))
                await panel.settle()
                #expect(try panel.isFocused(boardField))
                #expect(try panel.text(of: boardField) == text)
                #expect(modelText(boardField, in: panel) == text)
            }
            #expect(panel.model.tasks[key] == task, "The task gets the letters")
            await panel.model.flush()
            #expect(try panel.file() == before, "The app writes the file of the task")
        }

        @Test(
            "T05-62 The change of an Agent does not go into the search field or the field for a new task below the panel",
            arguments: BoardField.allCases, [Field.title, .description]
        )
        private func agentChangeBelowThePanel(_ boardField: BoardField, _ field: Field) async throws {
            let (panel, editor) = try await coveredPanel(boardField, below: field)
            defer { panel.close() }
            editor.type("Bu")
            try panel.write("Agent\n" + rows, title: "Agent title", tags: "Agent, Bug")
            await panel.model.reload()
            await panel.settle()
            let before = try panel.file()
            let task = panel.model.tasks[key]
            #expect(try panel.text(of: boardField) == "Bu")
            editor.type("y")
            await panel.settle()
            #expect(try panel.text(of: boardField) == "Buy")
            #expect(modelText(boardField, in: panel) == "Buy")
            #expect(panel.text(of: .title) == "Agent title")
            #expect(panel.text(of: .tags) == "Agent, Bug")
            #expect(panel.text(of: .description) == "Agent\n" + rows)
            #expect(panel.model.tasks[key] == task, "The task gets the letters")
            await panel.model.flush()
            #expect(try panel.file() == before, "The app writes the file of the task")
        }

        @Test(
            "T05-63 An unfinished letter in a field below the panel does not go into the task",
            arguments: [(BoardField.search, Field.title), (.search, .description), (.newTask, .title), (.newTask, .description)], Leaving.allCases
        )
        private func letterBelowThePanel(_ place: (boardField: BoardField, field: Field), _ leaving: Leaving) async throws {
            let (panel, editor) = try await coveredPanel(place.boardField, below: place.field, typed: "Buy")
            defer { panel.close() }
            let before = try panel.file()
            let task = panel.model.tasks[key]
            editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
            editor.startLetter("কি")
            await panel.settle()
            switch leaving {
            case .focusMoves: try panel.moveFocus(to: panel.view(of: .tags))
            case .panelCloses: panel.model.openTask = nil
            case .otherTaskOpens: panel.model.openTask = other
            }
            await panel.settle()
            #expect(panel.model.tasks[key] == task, "The task gets the letter")
            await panel.model.flush()
            #expect(try panel.file() == before, "The app writes the file of the task")
            #expect(try await panel.savedTasks()[other]?.description == "Other text\n")
            if leaving == .focusMoves { #expect(modelText(place.boardField, in: panel) == "Buyকি") }
        }

        @Test("T05-64 An unfinished letter is in the file before the app closes", arguments: Field.allCases, [false, true])
        private func quit(_ field: Field, hasOtherEdit: Bool) async throws {
            _ = try #require(TestApplication.start())
            let delegate = AppDelegate()
            let panel = try await Panel(delegate: delegate)
            defer { panel.close() }
            let editor = try await panel.editor(of: field)
            await panel.putCursor(after: field.word, in: editor)
            editor.startLetter("কি")
            await panel.settle()
            if hasOtherEdit { panel.model.edit(key) { $0.priority = .high } }
            panel.app.closeAnswers = []
            panel.app.alerts = 0
            let answer = delegate.applicationShouldTerminate(panel.app)
            if answer == .terminateLater {
                try #require(await panel.waits { !panel.app.closeAnswers.isEmpty }, "The app does not close")
                #expect(panel.app.closeAnswers == [true])
            }
            #expect(answer != .terminateCancel)
            #expect(panel.app.alerts == 0)
            let saved = try #require(try await panel.fileTasks()[key])
            for other in Field.allCases {
                let old = other == .title ? "Alpha beta" : other == .tags ? "Bug, Design" : start
                #expect(other.text(of: saved) == (other == field ? old.replacing(field.word, with: field.word + "কি") : old))
            }
            #expect(saved.priority == (hasOtherEdit ? Priority.high : Priority.none))
        }

        @Test("T05-65 The cursor and the selection stay at the same text, and Undo keeps the change of an Agent", arguments: Field.allCases, [0, 3])
        private func agentChangeBeforeTheCursor(_ field: Field, selected: Int) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            let editor = try await panel.editor(of: field)
            await panel.putCursor(after: field.word, in: editor)
            editor.type("s")
            await panel.draws()
            await panel.model.flush()
            let word = field.word + "s"
            let end = NSMaxRange(NSString(string: editor.string).range(of: word))
            editor.setSelectedRange(NSRange(location: end - selected, length: selected))
            await panel.settle()

            let typed = [Field.title: "Alpha beta", .tags: "Bug, Design", .description: start]
                .mapValues { $0.replacing(field.word, with: word) }
            func write(_ first: String) throws {
                try panel.write(
                    field == .description ? first + "\n" + start.replacing(field.word, with: word) : start,
                    title: field == .title ? first + " " + (typed[.title] ?? "") : "Alpha beta",
                    tags: field == .tags ? first + ", " + (typed[.tags] ?? "") : "Bug, Design"
                )
            }
            for first in ["Agent", "Agent two"] {
                try write(first)
                await panel.model.reload()
                await panel.settle()
                let text = editor.string
                let place = NSMaxRange(NSString(string: text).range(of: word))
                #expect(text.hasPrefix(first), "The change does not show")
                #expect(editor.selectedRange() == NSRange(location: place - selected, length: selected))
            }
            let whole = editor.string
            panel.undoAll()
            await panel.settle()
            #expect([whole, whole.replacing(word, with: field.word)].contains(editor.string), "Undo damages the text")
            #expect(panel.model.tasks[key].map(field.text) == editor.string)
            #expect(try await panel.savedTasks()[key].map(field.text) == editor.string)
        }

        @Test("T05-65 Undo from a different field keeps the change of an Agent", arguments: [Field.title, .tags])
        private func undoFromAnotherField(_ field: Field) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            let editor = try await panel.editor()
            await panel.putCursor(after: "brown", in: editor)
            editor.type("s")
            await panel.draws()
            await panel.model.flush()
            _ = try await panel.editor(of: field)
            let typed = "Agent\n" + start.replacing("brown", with: "browns")
            try panel.write(typed)
            await panel.model.reload()
            await panel.settle()
            #expect(panel.text(of: .description) == typed)
            panel.undoAll()
            await panel.settle()
            let text = try #require(panel.text(of: .description))
            #expect([typed, "Agent\n" + start].contains(text), "Undo damages the text")
            #expect(try await panel.savedTasks()[key]?.description == text)
        }

        @Test("T05-65 A letter that was not finished when the person left the field stays when the person comes back and types", arguments: Field.allCases)
        private func comesBackAfterALetter(_ field: Field) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            let first = try await panel.editor(of: field)
            await panel.putCursor(after: field.word, in: first)
            first.startLetter("কি")
            await panel.draws()
            try panel.moveFocus(to: panel.view(of: field == .title ? .tags : .title))
            await panel.settle()
            let editor = try await panel.editor(of: field)
            #expect(!editor.hasMarkedText())
            await panel.putCursor(after: field.word + "কি", in: editor)
            editor.type("s")
            await panel.settle()
            #expect(editor.string.contains(field.word + "কিs"))
            #expect(try await panel.savedTasks()[key].map(field.text)?.contains(field.word + "কিs") == true)
        }

        @Test("T05-66 Tab, Shift-Tab, Return and Escape do the same as before in each field", arguments: Field.allCases, Key.allCases)
        private func keys(_ field: Field, _ pressed: Key) async throws {
            let panel = try await Panel(showsBoard: true)
            defer { panel.close() }
            let editor = try await panel.editor(of: field)
            await panel.putCursor(after: field.word, in: editor)
            editor.type("s")
            await panel.settle()
            var text = editor.string
            let place = editor.selectedRange()
            try await panel.press(pressed)

            let next: Field? = switch (field, pressed) {
            case (_, .escape): field
            case (.title, .tab), (.description, .shiftTab): .tags
            case (.tags, .tab), (.description, .enter): .description
            case (.tags, .shiftTab): .title
            default: nil
            }
            #expect(panel.focusedField == next)
            let shown = window(panel)
            switch (field, pressed) {
            case (_, .escape): #expect(shown?.selectedRange() == place)
            case (.title, .tab), (.tags, .shiftTab), (.description, .shiftTab):
                #expect(shown?.selectedRange() == NSRange(location: 0, length: shown?.string.utf16.count ?? 0), "The text is not selected")
            case (.description, .tab): #expect(try panel.isFocused(.search))
            case (.description, .enter):
                text = text.replacing("browns", with: "browns\n")
                #expect(shown?.selectedRange() == NSRange(location: place.location + 1, length: 0))
            case (.title, .enter), (.tags, .enter): #expect(shown == nil, "A text field has the focus")
            default: break
            }
            #expect(panel.text(of: field) == text)
            #expect(panel.model.openTask == key)
            let saved = try #require(try await panel.savedTasks()[key])
            #expect(field.text(of: saved) == text)
        }

        private func window(_ panel: Panel) -> NSTextView? { panel.window.firstResponder as? NSTextView }

        @Test("T05-66 The three fields have the same names, kinds, texts and hints for Accessibility as before")
        func accessibility() async throws {
            let panel = try await Panel(showsBoard: true)
            defer { panel.close() }
            panel.app.setAccessibility(true)
            defer { panel.app.setAccessibility(false) }
            #expect(await panel.waits { panel.accessibleFields().count == 3 })
            #expect(panel.accessibleFields() == [
                AccessibleField(role: "AXTextField", label: "Title", value: "Alpha beta", hint: "Title"),
                AccessibleField(role: "AXTextField", label: "Tags", value: "Bug, Design", hint: "Bug, Design"),
                AccessibleField(role: "AXTextArea", label: "Description", value: start, hint: nil),
            ])
        }
    }
}
