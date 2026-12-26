import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import SwiftUI
import Testing

private nonisolated let days = (first: Day("2027-01-01")!, second: Day("2027-01-02")!)

private nonisolated enum Place: String, CaseIterable, CustomTestStringConvertible {
    case title, status, priority, tags, due, description

    var testDescription: String { rawValue }
    var field: TaskField { TaskField(rawValue: rawValue)! }

    func set(in task: inout BoardTask, isMine: Bool) {
        switch self {
        case .title: task.title = isMine ? "Mine" : "Theirs"
        case .status: task.status = isMine ? "Done" : "In Progress"
        case .priority: task.priority = isMine ? .high : .low
        case .tags: task.tags = [isMine ? "Mine" : "Theirs"]
        case .due: task.due = Due(day: isMine ? days.first : days.second, remind: .morning)
        case .description: task.description = isMine ? "Mine\n" : "Theirs\n"
        }
    }
}

extension ViewTests {
    @Suite(.serialized, .timeLimit(.minutes(2))) struct ConflictViewTests {
        private func makeConflict(in panel: Panel, _ places: [Place] = [.description]) async throws {
            var base = try #require(panel.model.tasks[key])
            base.due = Due(day: Day("2027-03-03")!, remind: .morning)
            try panel.write(file: TaskFile.encode(base, over: nil))
            await panel.model.reload()
            var theirs = base
            for place in places { place.set(in: &theirs, isMine: false) }
            panel.model.edit(key) { task in for place in places { place.set(in: &task, isMine: true) } }
            try panel.write(file: TaskFile.encode(theirs, over: nil))
            await panel.model.flush()
            try #require(panel.model.conflicts[key]?.fields == TaskField.allCases.filter(places.map(\.field).contains))
            await panel.settle()
        }

        private func show(in panel: Panel, height: Double = 900) async {
            panel.state.comparedTask = key
            panel.window.setContentSize(NSSize(width: 900, height: height))
            panel.window.contentView = NSHostingView(
                rootView: ConflictSheet(key: key).environment(panel.model).environment(panel.state)
            )
            panel.window.contentView?.layoutSubtreeIfNeeded()
            await panel.settle()
        }

        private func views<Kind: NSView>(in view: NSView?, _ kind: Kind.Type) -> [Kind] {
            guard let view else { return [] }
            return [view as? Kind].compactMap(\.self) + view.subviews.flatMap { views(in: $0, kind) }
        }

        private func locked(in panel: Panel) throws -> Set<Place> {
            var locked: Set<Place> = []
            for (field, place) in [(Field.title, Place.title), (.tags, .tags), (.description, .description)] {
                if try (panel.view(of: field) as? NSTextView)?.isEditable == false { locked.insert(place) }
            }
            for (name, place) in [("Status", Place.status), ("Priority", .priority)] {
                let states = panel.isEnabled(name)
                try #require(!states.isEmpty, "The panel has no \(name)")
                if !states.contains(true) { locked.insert(place) }
            }
            let pickers = views(in: panel.window.contentView, NSDatePicker.self)
            try #require(pickers.count == 2)
            let button = panel.isEnabled("Remove the due date")
            try #require(!button.isEmpty)
            if pickers.allSatisfy({ !$0.isEnabled }), !button.contains(true) { locked.insert(.due) }
            if pickers.contains(where: { !$0.isEnabled }) { try #require(locked.contains(.due), "Only a part of the due date is locked") }
            return locked
        }

        @Test("T10-53 Only the field in the conflict is locked in the panel, and it opens after the answer", arguments: Place.allCases)
        private func lockedFields(_ place: Place) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            try await makeConflict(in: panel, [place])
            #expect(try locked(in: panel) == [place])
            await panel.model.resolve(key, choosing: [place.field: .mine])
            await panel.settle()
            #expect(try locked(in: panel) == [])
        }

        @Test("T10-53 The keyboard and Undo do not change a locked text", arguments: Field.allCases)
        func keyboardAndUndo(_ field: Field) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            let editor = try await panel.editor(of: field)
            await panel.putCursor(after: field.word, in: editor)
            editor.type("X")
            await panel.settle()
            try panel.write("Theirs\n", title: "Theirs", tags: "Theirs")
            await panel.model.flush()
            await panel.settle()
            let locked: TaskField = field == .title ? .title : field == .tags ? .tags : .description
            try #require(panel.model.conflicts[key]?.fields == [locked])
            let before = try panel.files(), conflict = panel.model.conflicts, task = panel.model.tasks[key]

            _ = await panel.chooseInEditMenu(.undo)
            panel.undoAll()
            try await panel.press("a", code: 0)
            await panel.settle()
            await panel.model.flush()
            #expect(panel.model.tasks[key] == task)
            #expect(try panel.files() == before)
            #expect(panel.model.conflicts == conflict)
            #expect(panel.text(of: field)?.hasPrefix("Theirs") == true)
        }

        @Test("T10-20 The person can type in a different field during a conflict")
        func otherField() async throws {
            let panel = try await Panel()
            defer { panel.close() }
            try await makeConflict(in: panel)
            let editor = try await panel.titleEditor()
            await panel.putCursor(after: "Alpha", in: editor)
            editor.type("X")
            let task = try #require(try await panel.savedTasks()[key])
            #expect(task.title == "AlphaX beta")
            #expect(task.description == "Theirs\n")
            #expect(panel.model.conflicts[key]?.fields == [.description])
        }

        @Test("T10-19 The panel and the card name the fields of the conflict, and the button opens the question", arguments: [
            ([Place.description], "the description"), ([.title, .description], "the title and the description"),
        ])
        private func banner(_ places: [Place], _ names: String) async throws {
            let panel = try await Panel(showsBoard: true)
            defer { panel.close() }
            panel.window.showOutsideTheScreens()
            #expect(!panel.shownTexts().contains("You and an agent"))
            try await makeConflict(in: panel, places)
            #expect(panel.shownTexts().contains("You and an agent changed \(names)"))
            #expect(panel.shownTexts().contains("Two versions of \(names)"))
            try panel.pressButton("Compare versions")
            await panel.settle()
            #expect(panel.state.comparedTask == key)
            #expect(await panel.waits { panel.window.sheetCount == 1 })
            #expect(panel.model.conflicts[key] != nil)
        }

        @Test("T10-12 The question shows both versions, and a button writes its version and closes the question", arguments: [Side.mine, .theirs])
        func answer(_ side: Side) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            try await makeConflict(in: panel)
            await show(in: panel)
            let texts = panel.shownTexts()
            for text in ["Which description do you want to keep?", "Your version", "Version on disk", "Mine", "Theirs"] {
                #expect(texts.contains(text), "“\(text)” does not show")
            }
            try panel.pressButton("Keep \(side == .mine ? "my" : "this") version of the description")
            #expect(await panel.waits { panel.state.comparedTask == nil })
            #expect(panel.model.conflicts.isEmpty)
            #expect(try await panel.fileTasks()[key]?.description == (side == .mine ? "Mine\n" : "Theirs\n"))
        }

        @Test("T10-14 The question with two fields has a row for each field, and it closes after the last answer")
        func twoFields() async throws {
            let panel = try await Panel()
            defer { panel.close() }
            try await makeConflict(in: panel, [.title, .description])
            await show(in: panel)
            #expect(panel.shownTexts().contains("Which versions do you want to keep?"))
            try panel.pressButton("Keep my version of the title")
            #expect(await panel.waits { panel.model.conflicts[key]?.fields == [.description] })
            await panel.settle()
            #expect(panel.state.comparedTask == key, "The question closes before the last answer")
            #expect(panel.isEnabled("Keep my version of the title").isEmpty)
            try panel.pressButton("Keep this version of the description")
            #expect(await panel.waits { panel.state.comparedTask == nil })
            let task = try #require(try await panel.fileTasks()[key])
            #expect(task.title == "Mine" && task.description == "Theirs\n")
        }

        @Test("T10-21 Escape closes the question, and the conflict stays")
        func escape() async throws {
            let panel = try await Panel()
            defer { panel.close() }
            try await makeConflict(in: panel)
            let before = try panel.files(), conflict = panel.model.conflicts
            await show(in: panel)
            try await panel.press(.escape)
            #expect(await panel.waits { panel.state.comparedTask == nil })
            await panel.model.flush()
            #expect(panel.model.conflicts == conflict)
            #expect(try panel.files() == before)
        }

        @Test("T10-50 The question shows the newest text of the Agent, and it closes when the conflict ends")
        func newestText() async throws {
            let panel = try await Panel()
            defer { panel.close() }
            try await makeConflict(in: panel)
            await show(in: panel)
            try panel.write("Newest\n")
            await panel.model.reload()
            await panel.settle()
            #expect(panel.shownTexts().contains("Newest"))
            #expect(!panel.shownTexts().contains("Theirs"))
            #expect(panel.state.comparedTask == key)
            try panel.write("Mine\n")
            await panel.model.reload()
            #expect(await panel.waits { panel.state.comparedTask == nil })
        }

        @Test("T10-51 The question stays open with an error when the file is broken")
        func brokenFile() async throws {
            let panel = try await Panel()
            defer { panel.close() }
            try await makeConflict(in: panel)
            await show(in: panel)
            try panel.write(file: "broken")
            try panel.pressButton("Keep my version of the description")
            #expect(await panel.waits { panel.model.actionError != nil })
            await panel.settle()
            #expect(panel.shownTexts().contains("Your answer was not saved"))
            #expect(panel.state.comparedTask == key)
            #expect(panel.model.conflicts[key]?.fields == [.description])
            try await panel.press(.escape)
            #expect(await panel.waits { panel.state.comparedTask == nil })
        }

        @Test("T10-55 Two very long versions scroll in a small window, and the buttons stay visible")
        func longVersions() async throws {
            let panel = try await Panel()
            defer { panel.close() }
            let lines = (1...400).map { "Line \($0) of a long text that needs more than one line in a small window" }.joined(separator: "\n")
            panel.model.edit(key) { $0.description = "Mine\n\(lines)\n" }
            try panel.write("Theirs\n\(lines)\n")
            await panel.model.flush()
            try #require(panel.model.conflicts[key]?.fields == [.description])
            await show(in: panel, height: 560)
            let content = try #require(panel.window.contentView)
            #expect(content.fittingSize.height <= 560, "The question is higher than the window")
            let long = views(in: content, NSScrollView.self).filter {
                ($0.documentView?.frame.height ?? 0) > $0.contentView.bounds.height * 2
            }
            #expect(long.count == 2, "Both versions must scroll by themselves")
            for name in ["Keep my version of the description", "Keep this version of the description"] {
                let button = try #require(panel.frame(ofButton: name))
                #expect(panel.window.frame.contains(button), "The button is outside the window")
            }
        }
    }
}
