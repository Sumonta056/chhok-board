import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import Testing

private nonisolated let rows = (1...60).map { "Row \($0) of the text\n" }.joined()

extension ViewTests {
    @Suite(.serialized, .timeLimit(.minutes(2))) struct PanelPointerTests {
        @Test("T05-72 The first click in the window puts the cursor in the Title or the Tags", arguments: [
            (Field.title, Field.description), (.title, .tags), (.tags, .description), (.tags, .title),
        ])
        private func firstClick(_ fields: (clicked: Field, before: Field)) async throws {
            let panel = try await Panel(showsBoard: true)
            defer { panel.close() }
            panel.window.showOutsideTheScreens()
            _ = try await panel.editor(of: fields.before)
            await panel.settle()
            let texts = Dictionary(uniqueKeysWithValues: Field.allCases.map { ($0, panel.text(of: $0)) })
            try #require(!panel.app.isActive && !panel.window.isKeyWindow)
            #expect(try panel.takesFirstClick(fields.clicked), "The first click only brings the window to the front")
            try await panel.click(fields.clicked)
            #expect(panel.focusedField == fields.clicked)
            (panel.window.firstResponder as? NSTextView)?.type("#")
            await panel.settle()
            let typed = try #require(panel.text(of: fields.clicked))
            #expect(typed.contains("#") && typed.replacing("#", with: "") == texts[fields.clicked])
            let saved = try #require(try await panel.savedTasks()[key])
            let tags = typed.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            #expect(fields.clicked.text(of: saved) == (fields.clicked == .tags ? tags.joined(separator: ", ") : typed))
            for field in Field.allCases where field != fields.clicked {
                #expect(panel.text(of: field) == texts[field])
                #expect(field.text(of: saved) == texts[field])
            }
        }

        @Test("T05-72 The first click in the window does not go to the Description, the same as before")
        func firstClickInTheDescription() async throws {
            let panel = try await Panel(showsBoard: true)
            defer { panel.close() }
            panel.window.showOutsideTheScreens()
            _ = try await panel.editor(of: .title)
            #expect(try !panel.takesFirstClick(.description))
            try await panel.click(.description)
            #expect(panel.focusedField == .title)
            #expect(panel.text(of: .description) == start)
        }

        private nonisolated enum Move: String, CaseIterable, CustomTestStringConvertible {
            case letter, enter, paste, moveToEndOfDocument, moveDown, moveRight, moveUp, moveToBeginningOfDocument

            var testDescription: String { rawValue }

            var row: String {
                switch self {
                case .moveUp, .moveToBeginningOfDocument: "Row 30 of the text"
                case .moveDown, .moveRight: "Row 2 of the text"
                default: "Row 60 of the text"
                }
            }
        }

        private func longPanel() async throws -> (panel: Panel, editor: NSTextView) {
            let panel = try await Panel(showsBoard: true, text: rows)
            return (panel, try await panel.editor())
        }

        @Test("T05-73 The panel scrolls until the cursor of the Description shows", arguments: Move.allCases)
        private func cursorGoesOut(_ move: Move) async throws {
            let (panel, editor) = try await longPanel()
            defer { panel.close() }
            await panel.putCursor(after: move.row, in: editor)
            let goesUp = move == .moveUp || move == .moveToBeginningOfDocument
            try await panel.scroll(to: goesUp ? panel.lastScrollPlace : 0)
            let before = try panel.scrollPlace
            switch move {
            case .letter: editor.type("s")
            case .enter: try await panel.press(.enter)
            case .paste: editor.type(String(repeating: "Pasted line\n", count: 20))
            case .moveToEndOfDocument: editor.doCommand(by: #selector(NSResponder.moveToEndOfDocument))
            case .moveToBeginningOfDocument: editor.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument))
            case .moveDown: for _ in 0..<45 { editor.doCommand(by: #selector(NSResponder.moveDown)) }
            case .moveUp: for _ in 0..<28 { editor.doCommand(by: #selector(NSResponder.moveUp)) }
            case .moveRight: for _ in 0..<850 { editor.doCommand(by: #selector(NSResponder.moveRight)) }
            }
            await panel.settle()
            #expect(try panel.showsCursor(in: editor), "The cursor does not show")
            #expect(try panel.scrollPlace != before)
            #expect(panel.focusedField == .description)
        }

        @Test("T05-73 The cursor shows after each Return at the lower edge of the panel")
        func returnAtTheEdge() async throws {
            let (panel, editor) = try await longPanel()
            defer { panel.close() }
            editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
            try await panel.scroll(to: panel.lastScrollPlace)
            try #require(try panel.showsCursor(in: editor))
            for number in 1...6 {
                try await panel.press(.enter)
                #expect(try panel.showsCursor(in: editor), "The cursor does not show after Return \(number)")
            }
        }

        @Test("T05-73 The panel does not move when the cursor already shows")
        func cursorShows() async throws {
            let (panel, editor) = try await longPanel()
            defer { panel.close() }
            await panel.putCursor(after: "Row 30 of the text", in: editor)
            try await panel.scroll(to: 400)
            try #require(try panel.showsCursor(in: editor))
            editor.type("s")
            await panel.settle()
            #expect(try panel.scrollPlace == 400)
            try await panel.press(.enter)
            #expect(try panel.scrollPlace == 400)
            for command in [#selector(NSResponder.moveDown), #selector(NSResponder.moveUp), #selector(NSResponder.moveRight)] {
                editor.doCommand(by: command)
                await panel.settle()
                #expect(try panel.scrollPlace == 400)
            }
        }

        private nonisolated enum Reader: String, CaseIterable, CustomTestStringConvertible {
            case cursorAbove, cursorBelow, cursorShows, noFocus, titleHasFocus

            var testDescription: String { rawValue }

            var row: String? {
                switch self {
                case .cursorAbove: "Row 1 of the text"
                case .cursorBelow: "Row 60 of the text"
                case .cursorShows: "Row 30 of the text"
                case .noFocus, .titleHasFocus: nil
                }
            }
        }

        @Test("T05-73 The change of an Agent does not scroll the panel", arguments: Reader.allCases, ["Agent line\n" + rows, rows + "Agent line\n"])
        private func agentChange(_ reader: Reader, _ text: String) async throws {
            let (panel, editor) = try await longPanel()
            defer { panel.close() }
            if let row = reader.row { await panel.putCursor(after: row, in: editor) }
            if reader == .noFocus { try #require(panel.window.makeFirstResponder(nil)) }
            if reader == .titleHasFocus { _ = try await panel.titleEditor() }
            let place = reader == .cursorBelow ? 0.0 : 400
            try await panel.scroll(to: place)
            if let row = reader.row, row != "Row 30 of the text" { try #require(try !panel.showsCursor(in: editor)) }
            try panel.write(text)
            await panel.model.reload()
            await panel.settle()
            #expect(panel.text(of: .description) == text, "The change does not show")
            #expect(try panel.scrollPlace == place)
            await panel.settle()
            #expect(try panel.scrollPlace == place)
        }
    }
}
