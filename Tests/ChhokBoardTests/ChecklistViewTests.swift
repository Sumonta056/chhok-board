import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import Foundation
import Testing

private func taskFile(_ entries: [String]) -> String {
    "---\ntitle: Alpha beta\nstatus: To Do\nchecklist:\n" + entries.map { "  - \"\($0)\"\n" }.joined() + "---\n\n\(start)"
}

extension Panel {
    var checklistFields: [LiveTextView] {
        liveFields
            .filter { $0.accessibilityLabel()?.hasPrefix("Checklist item") == true }
            .sorted { $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY }
    }

    fileprivate func field(named name: String) throws -> LiveTextView {
        try #require(liveFields.first { $0.accessibilityLabel() == name })
    }

    private var liveFields: [LiveTextView] {
        var found: [LiveTextView] = []
        var views = window.contentView.map { [$0] } ?? []
        while let view = views.popLast() {
            if let field = view as? LiveTextView { found.append(field) }
            views += view.subviews
        }
        return found
    }

    fileprivate var checklist: [ChecklistItem]? { model.tasks[key]?.checklist }

    fileprivate func change(checklist entries: [String]) async throws {
        try write(file: taskFile(entries))
        await model.reload()
        await settle()
    }

    fileprivate func pressDelete(_ type: NSEvent.EventType = .keyDown, isRepeat: Bool = false) async throws {
        let event = try #require(NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: "\u{7F}", charactersIgnoringModifiers: "\u{7F}", isARepeat: isRepeat, keyCode: 51
        ))
        app.heldEvent = event
        window.sendEvent(event)
        await settle()
        app.heldEvent = nil
    }
}

extension ViewTests {
    @Suite(.serialized, .timeLimit(.minutes(3))) struct ChecklistViewTests {
        private func opened(_ entries: [String]) async throws -> Panel {
            let panel = try await Panel()
            try await panel.change(checklist: entries)
            try #require(panel.checklistFields.count == entries.count)
            return panel
        }

        @Test("T11-43 Add an item puts the cursor in the empty item each time, also after more than one click", arguments: [2, 3], [false, true])
        func addAnItemAgain(clicks: Int, hasItems: Bool) async throws {
            let panel = hasItems ? try await opened(["[ ] One"]) : try await Panel()
            defer { panel.close() }
            let title = try panel.field(named: "Title")
            for _ in 0..<2 {
                for _ in 0..<clicks {
                    try panel.pressButton("Add an item")
                    await panel.settle()
                    let empty = try #require(panel.checklistFields.last)
                    #expect(empty.string.isEmpty)
                    #expect(panel.window.firstResponder === empty, "The cursor is not in the empty item")
                }
                try panel.moveFocus(to: title)
                await panel.settle()
                #expect(panel.window.firstResponder === title)
            }
            #expect(panel.checklistFields.count == (hasItems ? 2 : 1))
            try await panel.change(checklist: ["[ ] One", "[ ] Agent"])
            #expect(panel.window.firstResponder === title, "The item takes the cursor without a click")
        }

        @Test("T11-44 The cursor stays in the item when an Agent changes its text, and all letters are saved", arguments: [
            (["[ ] First", "[ ] One mine, see log", "[ ] Two"], 1, "One mine", ["First", "One mineabc, see log", "Two"]),
            (["[ ] First", "[x] One mine, see log", "[ ] Two"], 1, "One mine", ["First", "One mineabc, see log", "Two"]),
            (["[ ] First", "[ ] Agent: One mine", "[ ] Two"], 1, "Agent: One mine", ["First", "Agent: One mineabc", "Two"]),
            (["[ ] First", "[ ] One mine, see log", "[ ] Two", "[ ] New"], 1, "One mine", ["First", "One mineabc, see log", "Two", "New"]),
            (["[ ] New", "[ ] First", "[ ] One mine, see log", "[ ] Two"], 2, "One mine", ["New", "First", "One mineabc, see log", "Two"]),
        ])
        func agentChangesTheItemWithTheCursor(entries: [String], place: Int, before: String, expected: [String]) async throws {
            let panel = try await opened(["[ ] First", "[ ] One", "[ ] Two"])
            defer { panel.close() }
            let field = panel.checklistFields[1]
            try panel.moveFocus(to: field)
            await panel.settle()
            field.type(" mine")
            #expect(try await panel.savedTasks()[key]?.checklist.map(\.text) == ["First", "One mine", "Two"])
            await panel.settle()
            try #require(panel.window.firstResponder === field)

            try await panel.change(checklist: entries)
            #expect(panel.window.firstResponder === field, "The cursor leaves the item")
            try #require(panel.checklistFields.count == entries.count)
            #expect(panel.checklistFields[place] === field)
            #expect(field.selectedRange() == NSRange(location: before.utf16.count, length: 0))
            for letter in "abc" { try await panel.press(String(letter), code: 0) }
            #expect(panel.checklistFields.map(\.string) == expected)
            #expect(try await panel.savedTasks()[key]?.checklist.map(\.text) == expected)
            #expect(panel.model.conflicts.isEmpty)
        }

        @Test("T11-44 The cursor stays in the item when both sides changed its text, and the conflict has the typed letters")
        func bothChangeTheItemWithTheCursor() async throws {
            let panel = try await opened(["[ ] One", "[ ] Two"])
            defer { panel.close() }
            let field = try #require(panel.checklistFields.first)
            try panel.moveFocus(to: field)
            await panel.settle()
            field.type(" mine")
            await panel.settle()
            try await panel.change(checklist: ["[ ] One agent", "[ ] Two"])
            #expect(field.string == "One mine")
            await panel.model.flush()
            await panel.settle()
            #expect(panel.model.conflicts[key]?.fields == [.checklist])
            #expect(panel.model.conflicts[key]?.mine.checklist.map(\.text) == ["One mine", "Two"])
            #expect(panel.checklistFields.map(\.string) == ["One agent", "Two"])
            #expect(panel.window.firstResponder === field, "The cursor leaves the item")
        }

        @Test("T11-44 No typed letter is lost without a conflict when an Agent removes the item with the cursor", arguments: [false, true])
        func agentRemovesTheItemWithTheCursor(isLast: Bool) async throws {
            let panel = try await opened(["[ ] One", "[ ] Two"])
            defer { panel.close() }
            let field = try #require(isLast ? panel.checklistFields.last : panel.checklistFields.first)
            try panel.moveFocus(to: field)
            await panel.settle()
            field.type(" mine")
            await panel.settle()
            try await panel.change(checklist: [isLast ? "[ ] One" : "[ ] Two"])
            await panel.model.flush()
            await panel.settle()
            let mine = isLast ? ["One", "Two mine"] : ["One mine", "Two"]
            let saved = try await panel.fileTasks()[key]?.checklist.map(\.text)
            let conflict = panel.model.conflicts[key]
            #expect(saved == mine || conflict?.fields == [.checklist] && conflict?.mine.checklist.map(\.text) == mine)
            #expect(panel.checklistFields.map(\.string) == saved)
        }

        private nonisolated enum Work: String, CaseIterable, CustomTestStringConvertible {
            case type, tick, add, move, remove

            var testDescription: String { rawValue }

            func applied(to items: [ChecklistItem]) -> [ChecklistItem] {
                var items = items
                let one = items.firstIndex { $0.text.hasPrefix("One") } ?? 0
                switch self {
                case .type: items[one].text = items[one].text.replacingOccurrences(of: "One", with: "Onex")
                case .tick: items[one].done = true
                case .add: items.append(ChecklistItem(text: "Mine", done: false))
                case .move: items.swapAt(one, one + 1)
                case .remove: items.removeAll { $0.text == "Two" }
                }
                return items
            }
        }

        private nonisolated enum AgentChange: String, CaseIterable, CustomTestStringConvertible {
            case addsLast, addsFirst, removes, changesText

            var testDescription: String { rawValue }

            var texts: [String] {
                switch self {
                case .addsLast: ["One", "Two", "Three", "Agent"]
                case .addsFirst: ["Agent", "One", "Two", "Three"]
                case .removes: ["One", "Two"]
                case .changesText: ["One, see log", "Two", "Three"]
                }
            }
        }

        @Test("T11-49 A change that comes before the change of an Agent shows keeps both changes", arguments: Work.allCases, AgentChange.allCases)
        private func changeBeforeTheChangeShows(work: Work, agent: AgentChange) async throws {
            let panel = try await opened(["[ ] One", "[ ] Two", "[ ] Three"])
            defer {
                panel.app.setAccessibility(false)
                panel.close()
            }
            if work == .add {
                try panel.pressButton("Add an item")
                await panel.settle()
            }
            let fields = panel.checklistFields
            let field = work == .add ? fields[3] : fields[work == .remove ? 1 : 0]
            try panel.moveFocus(to: field)
            await panel.settle()
            let action: () -> Bool = switch work {
            case .type: { field.type("x"); return true }
            case .add: { field.type("Mine"); return true }
            case .tick: try panel.preparedPress("One")
            case .move: try panel.preparedPress("Move One", action: "Move down")
            case .remove: try panel.preparedPress("Remove Two")
            }
            await panel.settle()
            let shown = panel.checklistFields.map(\.string)

            try panel.write(file: taskFile(agent.texts.map { "[ ] \($0)" }))
            panel.model.tasks = try await panel.fileTasks()
            try #require(panel.checklist?.map(\.text) == agent.texts)
            try #require(panel.checklistFields.map(\.string) == shown, "The change of the Agent already shows")
            #expect(action())
            await panel.settle()

            let expected = work.applied(to: agent.texts.map { ChecklistItem(text: $0, done: false) })
            #expect(panel.checklist == expected)
            #expect(try await panel.savedTasks()[key]?.checklist == expected)
            await panel.settle()
            #expect(panel.checklistFields.map(\.string) == expected.map(\.text))
            #expect(panel.model.conflicts.isEmpty)
        }

        @Test("T11-50 An unfinished letter is not lost without a conflict when an Agent removes its item", arguments: [0, 1], [false, true])
        func agentRemovesTheItemWithALetter(place: Int, hasUnsavedText: Bool) async throws {
            let panel = try await opened(["[ ] One", "[ ] Two"])
            defer { panel.close() }
            let field = panel.checklistFields[place]
            try panel.moveFocus(to: field)
            await panel.settle()
            if hasUnsavedText { field.type(" mine") }
            await panel.settle()
            field.startLetter("ক")
            try #require(field.hasMarkedText())
            let text = field.string
            try #require(text.hasSuffix("ক"))

            let other = ["Two", "One"][place]
            try await panel.change(checklist: ["[ ] \(other)"])
            await panel.model.flush()
            await panel.settle()
            if field.window != nil, field.hasMarkedText() { field.type("ক") }
            let saved = try await panel.savedTasks()[key]?.checklist.map(\.text) ?? []
            await panel.settle()
            let conflict = panel.model.conflicts[key]
            let isInConflict = conflict?.fields == [.checklist] && conflict?.mine.checklist.contains { $0.text == text } == true
            #expect(saved.contains(text) || isInConflict, "The letter is lost")
            #expect(saved.contains(other))
            #expect(panel.checklistFields.map(\.string) == saved)
        }

        @Test("T11-50 An item with an unfinished letter stays removed when the person removes it")
        func personRemovesTheItemWithALetter() async throws {
            let panel = try await opened(["[ ] One", "[ ] Two"])
            defer { panel.close() }
            let field = panel.checklistFields[0]
            try panel.moveFocus(to: field)
            await panel.settle()
            field.startLetter("ক")
            try #require(field.hasMarkedText())
            try panel.pressButton("Remove One")
            await panel.settle()
            #expect(try await panel.savedTasks()[key]?.checklist.map(\.text) == ["Two"])
            #expect(panel.checklistFields.map(\.string) == ["Two"])
            #expect(panel.model.conflicts.isEmpty)
        }

        private nonisolated enum Step: String, CaseIterable, CustomTestStringConvertible {
            case agentAddsFirst, agentRemovesFirst, move, remove, add

            var testDescription: String { rawValue }

            var texts: [String] {
                switch self {
                case .agentAddsFirst: ["Agent", "One", "Two", "Three"]
                case .agentRemovesFirst: ["Two", "Three"]
                case .move: ["Two", "One", "Three"]
                case .remove: ["Two", "Three"]
                case .add: ["One", "Two", "Three", ""]
                }
            }
        }

        @Test("T11-52 The fields have their numbers in the order on screen after each change", arguments: Step.allCases)
        private func namesAfterAChange(step: Step) async throws {
            let panel = try await opened(["[ ] One", "[ ] Two", "[ ] Three"])
            defer {
                panel.app.setAccessibility(false)
                panel.close()
            }
            #expect(panel.checklistFields.map { $0.accessibilityLabel() } == (1...3).map { "Checklist item \($0)" })
            try panel.moveFocus(to: panel.checklistFields[0])
            await panel.settle()
            switch step {
            case .agentAddsFirst, .agentRemovesFirst: try await panel.change(checklist: step.texts.map { "[ ] \($0)" })
            case .move: #expect(try panel.preparedPress("Move One", action: "Move down")())
            case .remove: #expect(try panel.preparedPress("Remove One")())
            case .add: try panel.pressButton("Add an item")
            }
            await panel.settle()
            let fields = panel.checklistFields
            try #require(fields.map(\.string) == step.texts)
            #expect(fields.map { $0.accessibilityLabel() } == (1...step.texts.count).map { "Checklist item \($0)" })
        }

        @Test("T11-53 The name of the check box is the text of the item, one time")
        func checkBoxName() async throws {
            let panel = try await opened(["[ ] One", "[x] কাজ শেষ"])
            defer { panel.close() }
            #expect(panel.checkBoxNames == ["One", "কাজ শেষ"])
            try await panel.change(checklist: ["[ ] One, see log", "[x] কাজ শেষ"])
            #expect(panel.checkBoxNames == ["One, see log", "কাজ শেষ"])
        }

        @Test("T11-47 A held Delete key removes the empty item and keeps the text of the item before it", arguments: [false, true])
        func heldDelete(isInTheMiddle: Bool) async throws {
            let panel = try await opened(isInTheMiddle ? ["[ ] One", "[ ] Middle", "[ ] Two"] : ["[ ] One"])
            defer {
                panel.app.heldEvent = nil
                panel.close()
            }
            if isInTheMiddle {
                let middle = panel.checklistFields[1]
                try panel.moveFocus(to: middle)
                middle.selectAll(nil)
                try await panel.pressDelete()
                try await panel.pressDelete(.keyUp)
            } else {
                try panel.pressButton("Add an item")
                await panel.settle()
            }
            let others = isInTheMiddle ? ["Two"] : []
            try #require(panel.checklistFields.map(\.string) == ["One", ""] + others)
            try #require(panel.window.firstResponder === panel.checklistFields[1])

            try await panel.pressDelete()
            for _ in 0..<5 { try await panel.pressDelete(isRepeat: true) }
            #expect(panel.checklistFields.map(\.string) == ["One"] + others, "The held key erases the item before")
            #expect(panel.checklist?.map(\.text) == ["One"] + others)
            #expect(panel.window.firstResponder === panel.checklistFields.first)

            try await panel.pressDelete(.keyUp)
            try await panel.pressDelete()
            #expect(panel.checklistFields.map(\.string) == ["On"] + others, "A new press does not work")
            try await panel.pressDelete(isRepeat: true)
            #expect(panel.checklistFields.map(\.string) == ["O"] + others, "A key that is held in a text does not work")
        }
    }

    @Suite(.serialized, .timeLimit(.minutes(2))) struct DropTests {
        private nonisolated enum Target: String, CaseIterable, CustomTestStringConvertible {
            case title = "Title", tags = "Tags", item = "Checklist item 1", description = "Description"

            var testDescription: String { rawValue }
        }

        private func opened(cursorIn target: Target) async throws -> (panel: Panel, field: LiveTextView) {
            let panel = try await Panel()
            try await panel.change(checklist: ["[ ] One", "[ ] Two"])
            let field = try panel.field(named: target.rawValue)
            try panel.moveFocus(to: field)
            await panel.settle()
            return (panel, field)
        }

        @Test("T11-45 A dropped file goes to the Attachments and changes no text", arguments: Target.allCases, [false, true])
        private func droppedFile(target: Target, hasText: Bool) async throws {
            let (panel, field) = try await opened(cursorIn: target)
            defer { panel.close() }
            let folder = FileManager.default.temporaryDirectory.appending(path: "ChhokBoardTests-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let url = folder.appending(path: "plan.pdf")
            try Data("plan".utf8).write(to: url)
            let item = NSPasteboardItem()
            item.setString(url.absoluteString, forType: .fileURL)
            if hasText { item.setString(url.path, forType: .string) }
            let before = panel.model.tasks[key]
            let texts = panel.checklistFields.map(\.string)
            let text = field.string

            let drag = try FakeDrag(item, over: field)
            defer { drag.end() }
            try drag.drop()
            #expect(await panel.waits { panel.model.attachments[key]?.isEmpty == false }, "The file is not in the Attachments")
            await panel.settle()
            #expect(panel.model.attachments[key]?.map(\.name) == ["plan.pdf"])
            #expect(field.string == text)
            #expect(panel.checklistFields.map(\.string) == texts)
            #expect(panel.model.tasks[key] == before)
        }

        @Test("T11-45 A dropped text without a file still goes into the text", arguments: Target.allCases)
        private func droppedText(target: Target) async throws {
            let (panel, field) = try await opened(cursorIn: target)
            defer { panel.close() }
            let item = NSPasteboardItem()
            item.setString("Dropped", forType: .string)
            let count = field.string.count

            let drag = try FakeDrag(item, over: field)
            defer { drag.end() }
            try drag.drop()
            await panel.settle()
            #expect(field.string.contains("Dropped"))
            #expect(field.string.count >= count + 7)
            #expect(panel.model.attachments[key, default: []].isEmpty)
        }
    }
}
