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

    fileprivate func changeUnseen(checklist entries: [String]) async throws {
        let shown = checklistFields.map(\.string)
        try write(file: taskFile(entries))
        model.tasks = try await fileTasks()
        try #require(checklist?.count == entries.count)
        try #require(checklistFields.map(\.string) == shown, "The change of the Agent already shows")
    }

    fileprivate func expectSaved(_ items: [ChecklistItem], sourceLocation: SourceLocation = #_sourceLocation) async throws {
        await settle()
        let saved = try await savedTasks()[key]?.checklist
        await settle()
        #expect(saved == items, "The file has different items", sourceLocation: sourceLocation)
        #expect(checklist == items, "The model has different items", sourceLocation: sourceLocation)
        #expect(checklistFields.map(\.string) == items.map(\.text), "The screen has different items", sourceLocation: sourceLocation)
        #expect(model.conflicts.isEmpty, sourceLocation: sourceLocation)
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

        @Test("T11-44 When both sides changed the item, the conflict has the typed letters, and the cursor leaves the locked item")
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
            #expect(!(panel.window.firstResponder is NSText), "The locked item keeps the cursor")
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

        @Test("T11-56 The time to show a change of an Agent grows in line with the number of items", arguments: [
            (1, 125, 500), (25, 25, 100),
        ])
        func timeToShowAChange(changed: Int, small: Int, large: Int) async throws {
            func time(_ count: Int) async throws -> Double {
                let texts = (0..<count).map { "Step \($0) of the plan" }
                let last = changed == 1 ? count / 2 : count - 1
                let first = changed == 1 ? last : 0
                let changedTexts = texts.enumerated().map { (first...last).contains($0) ? $1 + ", see log" : $1 }
                let panel = try await opened(texts.map { "[ ] \($0)" })
                defer { panel.close() }
                var times: [Double] = []
                for shown in [changedTexts, texts, changedTexts] {
                    try panel.write(file: taskFile(shown.map { "[ ] \($0)" }))
                    let tasks = try await panel.fileTasks()
                    let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                    panel.model.tasks = tasks
                    await panel.settle()
                    times.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start))
                    #expect(panel.checklistFields.map(\.string) == shown)
                }
                return try #require(times.min())
            }
            let smallTime = try await time(small)
            let largeTime = try await time(large)
            let growth = largeTime / smallTime
            #expect(growth < 10, "4 times more items need \(growth) times more time")
        }

        @Test("T11-57 An item that an Agent removed stays removed when the person types only a space in it", arguments: [0, 1])
        func spaceInARemovedItem(place: Int) async throws {
            let panel = try await opened(["[ ] One", "[ ] Two"])
            defer { panel.close() }
            let field = panel.checklistFields[place]
            try panel.moveFocus(to: field)
            await panel.settle()
            let other = ChecklistItem(text: ["Two", "One"][place], done: false)
            try await panel.changeUnseen(checklist: ["[ ] \(other.text)"])
            field.type(" ")
            try await panel.expectSaved([other])

            try panel.pressButton("Add an item")
            await panel.settle()
            try #require(panel.checklistFields.last).type("New")
            try await panel.expectSaved([other, ChecklistItem(text: "New", done: false)])
        }

        private nonisolated enum LetterEnd: String, CaseIterable, CustomTestStringConvertible {
            case cancelled, finished

            var testDescription: String { rawValue }
        }

        @Test("T11-57 An unfinished letter in an item that an Agent removed keeps the item only when the person finishes it", arguments: LetterEnd.allCases, [false, true])
        private func letterInARemovedItem(end: LetterEnd, ticksOther: Bool) async throws {
            let panel = try await opened(["[ ] One", "[ ] Two"])
            defer {
                panel.app.setAccessibility(false)
                panel.close()
            }
            let field = panel.checklistFields[0]
            try panel.moveFocus(to: field)
            await panel.settle()
            let tick = try panel.preparedPress("Two")
            await panel.settle()
            field.startLetter("ক")
            try #require(field.hasMarkedText())
            try await panel.changeUnseen(checklist: ["[ ] Two"])
            if ticksOther { #expect(tick()) }
            switch end {
            case .cancelled: field.startLetter("")
            case .finished: field.type("ক")
            }
            try #require(!field.hasMarkedText())
            let letter = end == .finished ? [ChecklistItem(text: "Oneক", done: false)] : []
            let two = ChecklistItem(text: "Two", done: ticksOther)
            try await panel.expectSaved(letter + [two])

            try panel.pressButton("Add an item")
            await panel.settle()
            try #require(panel.checklistFields.last).type("New")
            try await panel.expectSaved(letter + [two, ChecklistItem(text: "New", done: false)])
        }

        private nonisolated enum OldPress: String, CaseIterable, CustomTestStringConvertible {
            case remove, tick, move

            var testDescription: String { rawValue }
        }

        @Test("T11-58 A press on an item that an Agent replaced does not change the new item", arguments: OldPress.allCases, [
            ("Pay the rent", false), ("Pay the rent", true), ("Order the tickets", false),
        ])
        private func pressOnAReplacedItem(work: OldPress, new: (text: String, done: Bool)) async throws {
            let (text, done) = new
            let box = done ? "[x]" : "[ ]"
            let panel = try await opened(["\(box) One", "[ ] Two", "[ ] Three"])
            defer {
                panel.app.setAccessibility(false)
                panel.close()
            }
            try panel.moveFocus(to: panel.checklistFields[0])
            await panel.settle()
            let press = switch work {
            case .remove: try panel.preparedPress("Remove One")
            case .tick: try panel.preparedPress("One")
            case .move: try panel.preparedPress("Move One", action: "Move down")
            }
            await panel.settle()
            try await panel.changeUnseen(checklist: ["\(box) \(text)", "[ ] Two", "[ ] Three"])
            _ = press()
            let others = ["Two", "Three"].map { ChecklistItem(text: $0, done: false) }
            try await panel.expectSaved([ChecklistItem(text: text, done: done)] + others)

            try panel.pressButton("Remove \(text)")
            try await panel.expectSaved(others)
        }

        @Test("T11-58 A letter that the person types in an item that an Agent replaced is not lost without a conflict")
        func letterInAReplacedItem() async throws {
            let panel = try await opened(["[ ] One", "[ ] Two"])
            defer { panel.close() }
            let field = panel.checklistFields[0]
            try panel.moveFocus(to: field)
            await panel.settle()
            try await panel.changeUnseen(checklist: ["[ ] Pay the rent", "[ ] Two"])
            field.type("x")
            let saved = try await panel.savedTasks()[key]?.checklist.map(\.text) ?? []
            await panel.settle()
            let mine = panel.model.conflicts[key]?.mine.checklist.map(\.text) ?? []
            #expect((saved + mine).contains { $0.contains("x") }, "The letter is lost")
            #expect(saved.contains { $0.replacing("x", with: "") == "Pay the rent" }, "The item of the Agent is lost")
            #expect(panel.checklistFields.map(\.string) == saved)
        }

        @Test("T11-58 A drag of an item that an Agent replaced does not move the new item", arguments: [
            nil, "Pay the rent", "Order the tickets",
        ])
        func dragOfAReplacedItem(text: String?) async throws {
            let panel = try await opened(["[ ] One", "[ ] Two", "[ ] Three"])
            defer { panel.close() }
            let state = ChecklistState(try #require(panel.checklist), key: key)
            let ids = state.draft.rows.map(\.id)
            state.middles = Dictionary(uniqueKeysWithValues: zip(ids, [10.0, 40, 70]))
            state.drag(ids[0], from: .zero, to: 14, in: panel.model)
            try #require(state.draft.rows.map(\.id) == ids)
            if let text { try await panel.changeUnseen(checklist: ["[ ] \(text)", "[ ] Two", "[ ] Three"]) }
            for place in [80.0, 84] { state.drag(ids[0], from: .zero, to: place, in: panel.model) }
            state.endDrag()
            let expected = text.map { [$0, "Two", "Three"] } ?? ["Two", "Three", "One"]
            #expect(state.draft.rows.map(\.text) == expected)
            try await panel.expectSaved(expected.map { ChecklistItem(text: $0, done: false) })
        }

        @Test("T10-53 A conflict in the checklist takes the cursor out of the item and locks tick, remove, add, move and drag until the answer")
        func lockedChecklist() async throws {
            let panel = try await opened(["[ ] One", "[ ] Two"])
            defer {
                panel.app.setAccessibility(false)
                panel.close()
            }
            let field = panel.checklistFields[0]
            try panel.moveFocus(to: field)
            await panel.settle()
            let works = [
                try panel.preparedPress("Two"), try panel.preparedPress("Remove One"),
                try panel.preparedPress("Add an item"), try panel.preparedPress("Move One", action: "Move down"),
            ]
            field.type("X")
            try panel.write(file: taskFile(["[ ] Theirs", "[ ] Two"]))
            await panel.model.flush()
            await panel.settle()
            let conflict = try #require(panel.model.conflicts[key])
            try #require(conflict.fields == [.checklist])
            #expect(conflict.mine.checklist.map(\.text) == ["OneX", "Two"])
            #expect(!(panel.window.firstResponder is NSText), "The locked item keeps the cursor")
            #expect(panel.checklistFields.allSatisfy { !$0.isEditable })

            let items = ["Theirs", "Two"].map { ChecklistItem(text: $0, done: false) }
            for work in works { _ = work() }
            await panel.settle()
            #expect(try await panel.savedTasks()[key]?.checklist == items)
            #expect(panel.checklist == items)
            #expect(panel.checklistFields.map(\.string) == items.map(\.text))
            #expect(panel.model.conflicts[key] == conflict)

            let state = ChecklistState(items, key: key)
            let ids = state.draft.rows.map(\.id)
            state.middles = Dictionary(uniqueKeysWithValues: zip(ids, [10.0, 40]))
            state.drag(ids[0], from: .zero, to: 60, in: panel.model)
            #expect(state.draft.rows.map(\.id) == ids)

            await panel.model.resolve(key, choosing: [.checklist: .mine])
            await panel.settle()
            #expect(panel.checklistFields.map(\.string) == ["OneX", "Two"])
            try panel.moveFocus(to: panel.checklistFields[1])
            await panel.settle()
            try panel.pressButton("Remove Two")
            await panel.settle()
            #expect(try await panel.savedTasks()[key]?.checklist.map(\.text) == ["OneX"])
        }

        @Test("T11-61 An item that an Agent removed stays when the person erases the typed letter and types again",
              arguments: [false, true], [false, true])
        func erasedLetterInARemovedItem(isLetterUnfinished: Bool, usesUndo: Bool) async throws {
            let panel = try await opened(["[ ] One", "[ ] Two"])
            defer { panel.close() }
            let field = panel.checklistFields[0]
            try panel.moveFocus(to: field)
            await panel.settle()
            if isLetterUnfinished {
                field.startLetter("ক")
                try #require(field.hasMarkedText())
                try await panel.change(checklist: ["[ ] Two"])
            } else {
                try await panel.changeUnseen(checklist: ["[ ] Two"])
                field.type("x")
            }
            let two = ChecklistItem(text: "Two", done: false)
            try await panel.expectSaved([ChecklistItem(text: isLetterUnfinished ? "Oneক" : "Onex", done: false), two])
            try #require(panel.window.firstResponder === field)

            if usesUndo {
                #expect(await panel.chooseInEditMenu(.undo), "Undo is not available")
            } else {
                try await panel.pressDelete()
            }
            try await panel.expectSaved([ChecklistItem(text: "One", done: false), two])
            #expect(panel.window.firstResponder === field, "The cursor leaves the item")
            field.type("z")
            try await panel.expectSaved([ChecklistItem(text: "Onez", done: false), two])
        }

        @Test("T11-63 The second of two changes of an Agent shows and is saved, also when the app already used the first one", arguments: [false, true])
        func twoChangesBeforeOneShows(typesInTheOther: Bool) async throws {
            let panel = try await opened(["[ ] One", "[ ] Two"])
            defer { panel.close() }
            let fields = panel.checklistFields
            if typesInTheOther {
                try panel.moveFocus(to: fields[1])
                await panel.settle()
            }
            try panel.write(file: taskFile(["[ ] One, first", "[ ] Two", "[ ] First"]))
            let first = try await panel.fileTasks()
            try panel.write(file: taskFile(["[ ] One, second", "[ ] Two"]))
            let second = try await panel.fileTasks()
            panel.model.tasks = first
            fields[0].showNewest()
            try #require(fields[0].string == "One, first" && panel.checklistFields.count == 2)
            panel.model.tasks = second
            if typesInTheOther { fields[1].type("x") }
            try await panel.expectSaved(["One, second", typesInTheOther ? "Twox" : "Two"].map { ChecklistItem(text: $0, done: false) })
        }

        @Test("T11-60 An item that an Agent removes while the person types in it stays between the same items", arguments: [
            (1, ["Gamma", "Delta"], ["Beta", "Gamma", "Delta"]),
            (2, ["Alpha", "Delta"], ["Alpha", "Gamma", "Delta"]),
            (2, ["Alpha", "Beta"], ["Alpha", "Beta", "Gamma"]),
        ], [false, true])
        func placeOfARemovedItem(change: (place: Int, agent: [String], expected: [String]), isLetterUnfinished: Bool) async throws {
            let names = ["Alpha", "Beta", "Gamma", "Delta"]
            let panel = try await opened(names.map { "[ ] \($0)" })
            defer { panel.close() }
            let field = panel.checklistFields[change.place]
            try panel.moveFocus(to: field)
            await panel.settle()
            if isLetterUnfinished {
                field.startLetter("ক")
                try #require(field.hasMarkedText())
                try await panel.change(checklist: change.agent.map { "[ ] \($0)" })
            } else {
                try await panel.changeUnseen(checklist: change.agent.map { "[ ] \($0)" })
                field.type("ক")
            }
            try await panel.expectSaved(change.expected.map {
                ChecklistItem(text: $0 == names[change.place] ? $0 + "ক" : $0, done: false)
            })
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
