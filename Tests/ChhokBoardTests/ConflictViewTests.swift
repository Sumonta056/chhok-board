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

private nonisolated struct Versions: Sendable, CustomTestStringConvertible {
    let mine: String, theirs: String
    var looksTheSame = false
    var hasEmpty = false

    var testDescription: String { "\(mine.debugDescription) and \(theirs.debugDescription)" }
}

private nonisolated let versions = [
    Versions(mine: "Mine\n", theirs: "Mine \n", looksTheSame: true),
    Versions(mine: "Mine\n\n\n", theirs: "Mine\n", looksTheSame: true),
    Versions(mine: "Mine\n", theirs: "\nMine\n", looksTheSame: true),
    Versions(mine: "First\nSecond\n", theirs: "First  \nSecond\n", looksTheSame: true),
    Versions(mine: "", theirs: "  \n", looksTheSame: true),
    Versions(mine: "", theirs: "\n\n", looksTheSame: true, hasEmpty: true),
    Versions(mine: "", theirs: "Theirs\n", hasEmpty: true),
    Versions(mine: "Mine\n", theirs: "", hasEmpty: true),
    Versions(mine: "No description\n", theirs: "", hasEmpty: true),
    Versions(mine: "Mine\n", theirs: "Theirs\n"),
]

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

        @Test("T15-27 A click on a Reminder of another Task closes the question, and the conflict waits for its answer")
        func reminderDuringTheQuestion() async throws {
            let panel = try await Panel(showsBoard: true)
            defer { panel.close() }
            panel.window.showOutsideTheScreens()
            try panel.writeProject("work", name: "Work")
            let text = "---\ntitle: Send the bill\nstatus: To Do\ndue: 2099-01-01\n---\nKeep me\n"
            try panel.write(file: text, to: "../work/x.md")
            await panel.model.reload()
            try await makeConflict(in: panel)
            let conflict = try #require(panel.model.conflicts[key])
            try panel.pressButton("Compare versions")
            try #require(await panel.waits { panel.window.sheetCount == 1 })

            panel.model.openReminder("work/x")
            #expect(await panel.waits { panel.state.comparedTask == nil }, "The question stays")
            let clicked = TaskKey(project: "work", id: "x")
            #expect(panel.model.openTask == clicked)
            #expect(panel.model.conflicts == [key: conflict])

            panel.model.openReminder("\(key.project)/\(key.id)")
            await panel.settle()
            try panel.pressButton("Compare versions")
            try #require(panel.state.comparedTask == key)
            panel.model.openReminder("\(key.project)/\(key.id)")
            await panel.settle()
            #expect(panel.state.comparedTask == key, "A click on the same Task closes the question")
            await panel.model.resolve(key, choosing: [.description: .mine])
            #expect(try await panel.fileTasks()[key]?.description == "Mine\n")
            #expect(panel.model.tasks[clicked]?.description == "Keep me\n")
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

        private func historyLog(in root: URL) throws -> String {
            let process = Process(), output = Pipe()
            process.executableURL = URL(filePath: "/usr/bin/git")
            process.arguments = ["-C", root.path, "log", "-p", "--format=", "--", "home/t1.md"]
            process.environment = ["PATH": "/usr/bin:/bin", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
            let data = try output.fileHandleForReading.readToEnd() ?? Data()
            process.waitUntilExit()
            try #require(process.terminationStatus == 0)
            return String(decoding: data, as: UTF8.self)
        }

        @Test("T10-56 A letter that is not finished when a conflict locks its field is in the version of the person",
              arguments: [Field.title, .description])
        func unfinishedLetter(_ field: Field) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            let root = await panel.model.disk.root
            panel.model.history = GitHistory(root: root)
            let editor = try await panel.editor(of: field)
            await panel.putCursor(after: field.word, in: editor)
            editor.type("X")
            await panel.settle()
            editor.startLetter("কি")
            await panel.settle()
            try #require(editor.hasMarkedText())
            let old = field == .title ? "Alpha beta" : start
            let typed = old.replacing(field.word, with: field.word + "Xকি")

            try panel.write("Theirs\n", title: field == .title ? "Theirs" : "Alpha beta")
            let onDisk = try panel.files()
            await panel.model.flush()
            await panel.settle()
            let conflict = try #require(panel.model.conflicts[key])
            #expect(conflict.fields == [field == .title ? .title : .description])
            #expect(field.text(of: conflict.mine) == typed, "The letter is lost")
            #expect(panel.text(of: field) == (field == .title ? "Theirs" : "Theirs\n"))
            #expect(!editor.hasMarkedText())
            await panel.model.flush()
            #expect(try panel.files() == onDisk)

            await panel.model.finishWork()
            let line = try #require(typed.split(separator: "\n").first { $0.contains("কি") })
            #expect(try historyLog(in: root).contains(line), "The letter is not in the history")
            await show(in: panel)
            #expect(panel.shownTexts().contains(line), "The question does not show the letter")
            try panel.pressButton("Keep my version of the \(field.rawValue)")
            #expect(await panel.waits { panel.state.comparedTask == nil })
            #expect(try await panel.fileTasks()[key].map(field.text) == typed)
        }

        @Test("T10-57 The question closes when the Task goes to the Trash, and Undo brings the conflict back")
        func trashDuringTheQuestion() async throws {
            let trash = ViewTrash()
            let panel = try await Panel(trash: trash)
            defer { panel.close() }
            try await makeConflict(in: panel, [.title, .description])
            let before = try panel.file().content, conflict = try #require(panel.model.conflicts[key])
            await show(in: panel)
            await panel.model.trash(key)
            #expect(await panel.waits { panel.state.comparedTask == nil }, "The question stays open")
            #expect(trash.texts.keys.sorted() == ["t1.md"])
            #expect(panel.model.conflicts.isEmpty)

            let undo = try #require(panel.model.notice?.undo)
            await undo()
            await panel.settle()
            #expect(panel.model.conflicts == [key: conflict])
            #expect(panel.state.comparedTask == nil, "The question opens again by itself")
            #expect(try panel.file().content == before)
            await show(in: panel)
            let texts = panel.shownTexts()
            #expect(texts.contains("Mine") && texts.contains("Theirs"))
            await panel.model.resolve(key, choosing: [.title: .mine, .description: .mine])
            #expect(try await panel.fileTasks()[key]?.description == "Mine\n")
        }

        private func panelToQuit() async throws -> (Panel, AppDelegate) {
            _ = try #require(TestApplication.start())
            let delegate = AppDelegate()
            let panel = try await Panel(delegate: delegate)
            delegate.model.history = GitHistory(root: AppPaths.root)
            try await makeConflict(in: panel)
            await delegate.model.finishWork()
            try #require(!delegate.model.hasUnfinishedWork)
            return (panel, delegate)
        }

        @Test("T10-59 The app asks about the answer when the disk does not answer during a quit", arguments: ["Keep open", "Close"])
        func quitDuringAnAnswer(_ button: String) async throws {
            let (panel, delegate) = try await panelToQuit()
            defer { panel.close() }
            let disk = DiskStop()
            Task { await delegate.model.disk.wait(for: disk) }
            defer { disk.release() }
            try #require(await panel.waits { disk.isBusy })
            let answer = Task { await delegate.model.resolve(key, choosing: [.description: .mine]) }
            await panel.settle()

            #expect(try await panel.quit(delegate, answer: button) == (button == "Close"))
            #expect(panel.app.alerts == 1, "The app does not ask")
            let texts = panel.app.alertTexts.joined(separator: "\n")
            #expect(texts.contains("Close before your answer is saved?"))
            #expect(texts.contains("history"))
            #expect(!texts.contains("Trash") && !texts.contains("project"))
            #expect(try historyLog(in: AppPaths.root).contains("+Mine\n"), "The version of the person is not in the history")
            disk.release()
            await answer.value
            #expect(try await panel.fileTasks()[key]?.description == "Mine\n")
            #expect(await panel.waits { !delegate.model.hasUnfinishedWork })
            #expect(try await panel.quit(delegate))
            #expect(panel.app.alerts == 0)
        }

        @Test("T10-59 The app closes after an answer with an error, and both versions are safe")
        func quitAfterAnError() async throws {
            let (panel, delegate) = try await panelToQuit()
            defer { panel.close() }
            let before = try panel.files()
            try panel.setReadOnly(true)
            defer { try? panel.setReadOnly(false) }
            await delegate.model.resolve(key, choosing: [.description: .mine])
            #expect(delegate.model.actionError != nil)
            #expect(try await panel.quit(delegate), "The app does not close")
            #expect(panel.app.alerts == 0)
            #expect(try panel.files() == before)
            let log = try historyLog(in: AppPaths.root)
            #expect(log.contains("+Mine\n") && log.contains("Theirs\n"))
        }

        private func answersAfterTwoClicks(gap: Int, on side: String) async throws -> (fields: [TaskField]?, time: Duration) {
            let panel = try await Panel()
            defer { panel.close() }
            try await makeConflict(in: panel, [.title, .status, .priority, .description])
            await show(in: panel, height: 560)
            panel.window.showOutsideTheScreens()
            await panel.settle()
            let button = try #require(panel.frame(ofButton: "Keep \(side) version of the title"))
            let place = NSPoint(x: button.midX, y: button.midY)
            try panel.click(at: place)
            let start = ContinuousClock.now
            try #require(await panel.waits { panel.model.conflicts[key]?.fields == [.status, .priority, .description] }, "The first click gives no answer")
            await panel.draws()
            try await Task.sleep(until: start + .milliseconds(gap), clock: .continuous)
            let time = ContinuousClock.now - start
            try panel.click(at: place, count: 2)
            await panel.settle()
            await panel.settle()
            await panel.model.finishWork()
            return (panel.model.conflicts[key]?.fields, time)
        }

        @Test("T10-61 A double click answers only one field", arguments: [120, 250], ["my", "this"])
        func doubleClick(_ gap: Int, _ side: String) async throws {
            var isDoubleClick = false
            for _ in 0..<5 where !isDoubleClick {
                let (fields, time) = try await answersAfterTwoClicks(gap: gap, on: side)
                isDoubleClick = time < .seconds(NSEvent.doubleClickInterval)
                if isDoubleClick { #expect(fields == [.status, .priority, .description], "The second click answers a different field") }
            }
            try #require(isDoubleClick, "The Mac is too busy for a double click")
        }

        @Test("T10-61 Slow clicks answer one field after the other")
        func slowClicks() async throws {
            let panel = try await Panel()
            defer { panel.close() }
            let places = [Place.title, .status, .priority, .description]
            try await makeConflict(in: panel, places)
            await show(in: panel, height: 560)
            panel.window.showOutsideTheScreens()
            await panel.settle()
            for (number, place) in places.enumerated().dropLast() {
                let button = try #require(panel.frame(ofButton: "Keep my version of the \(place.rawValue)"))
                try panel.click(at: NSPoint(x: button.midX, y: button.midY))
                let rest = places.dropFirst(number + 1).map(\.field)
                #expect(await panel.waits { panel.model.conflicts[key]?.fields == rest }, "The click on the \(place) gives no answer")
                try await Task.sleep(for: .seconds(NSEvent.doubleClickInterval + 0.2))
                await panel.settle()
            }
            let task = try #require(try await panel.fileTasks()[key])
            #expect(task.title == "Mine" && task.status == "Done" && task.priority == .high)
            #expect(task.description == "Theirs\n")
        }

        @Test("T10-77 An answer through VoiceOver or the keyboard directly after a double click with the mouse counts",
              arguments: [true, false])
        func voiceOverAfterADoubleClick(onAButton isAnswer: Bool) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            try await makeConflict(in: panel, [.title, .status, .priority, .description])
            await show(in: panel, height: 560)
            panel.window.showOutsideTheScreens()
            await panel.settle()
            let frame = try #require(panel.frame(ofButton: "Keep my version of the title"))
            let place = NSPoint(x: isAnswer ? frame.midX : frame.maxX + 8, y: frame.midY)
            if isAnswer {
                for count in 1...2 { try panel.click(at: place, count: count) }
            } else {
                panel.app.sentEvent = try panel.event(.leftMouseUp, at: place, count: 2)
            }
            let rest: [TaskField] = isAnswer ? [.status, .priority, .description] : [.title, .status, .priority, .description]
            try #require(await panel.waits { panel.model.conflicts[key]?.fields == rest })
            await panel.draws()
            try #require(NSApp.currentEvent?.clickCount == 2)
            try panel.pressButton("Keep my version of the \(rest[0].rawValue)")
            #expect(await panel.waits { panel.model.conflicts[key]?.fields == Array(rest.dropFirst()) }, "The answer does not count")
            panel.app.sentEvent = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.window.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ",
                isARepeat: false, keyCode: 49
            ))
            try panel.pressButton("Keep this version of the \(rest[1].rawValue)")
            #expect(await panel.waits { panel.model.conflicts[key]?.fields == Array(rest.dropFirst(2)) }, "The answer does not count")
        }

        private func isOpenAfterTheLastAnswer(_ side: String) async throws -> (isOpen: Bool, time: Duration) {
            let panel = try await Panel()
            defer { panel.close() }
            try await makeConflict(in: panel)
            await show(in: panel)
            panel.window.showOutsideTheScreens()
            await panel.settle()
            let button = try #require(panel.frame(ofButton: "Keep \(side) version of the description"))
            let place = NSPoint(x: button.midX, y: button.midY)
            let start = ContinuousClock.now
            try panel.click(at: place)
            try #require(await panel.waits { panel.model.conflicts[key] == nil }, "The click gives no answer")
            await panel.settle()
            let files = try panel.files(), isOpen = panel.state.comparedTask == key, time = ContinuousClock.now - start
            try panel.click(at: place, count: 2)
            #expect(await panel.waits { panel.state.comparedTask == nil }, "The question does not close")
            #expect(try panel.files() == files)
            return (isOpen, time)
        }

        @Test("T10-78 The question stays in front of the window until a double click on the last answer is over", arguments: ["my", "this"])
        func doubleClickOnTheLastAnswer(_ side: String) async throws {
            var isDoubleClick = false
            for _ in 0..<5 where !isDoubleClick {
                let (isOpen, time) = try await isOpenAfterTheLastAnswer(side)
                isDoubleClick = time < .seconds(NSEvent.doubleClickInterval)
                if isDoubleClick { #expect(isOpen, "The second click goes to the window behind the question") }
            }
            try #require(isDoubleClick, "The Mac is too busy for a double click")
        }

        @Test("T10-63 The question says when two versions look the same, and it marks an empty version", arguments: versions)
        private func versionsThatLookTheSame(_ versions: Versions) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            panel.model.edit(key) { $0.description = versions.mine }
            try panel.write(versions.theirs)
            await panel.model.flush()
            try #require(panel.model.conflicts[key]?.fields == [.description])
            await show(in: panel)
            let texts = panel.shownTexts().components(separatedBy: "\n")
            #expect(texts.contains("The versions differ only in spaces or line breaks.") == versions.looksTheSame)
            if versions.hasEmpty { #expect(texts.contains("Empty"), "An empty version has no sign") }
            if !versions.mine.isEmpty, !versions.theirs.isEmpty { #expect(!texts.contains("Empty")) }
        }

        @Test("T10-63 A question with two fields also says when two versions look the same, and it marks empty Tags")
        func fieldsThatLookTheSame() async throws {
            let panel = try await Panel()
            defer { panel.close() }
            panel.model.edit(key) { task in
                task.tags = ["Mine"]
                task.description = "Text\n"
            }
            try panel.write("Text \n", tags: "")
            await panel.model.flush()
            try #require(panel.model.conflicts[key]?.fields == [.tags, .description])
            await show(in: panel)
            let texts = panel.shownTexts().components(separatedBy: "\n")
            #expect(texts.contains("The versions differ only in spaces or line breaks."))
            #expect(texts.contains("Empty"))
            await panel.model.resolve(key, choosing: [.description: .mine])
            await panel.settle()
            #expect(!panel.shownTexts().contains("The versions differ only in spaces or line breaks."))
        }

        @Test("T10-65 The question with two very long versions stays inside the real window, also when the window gets smaller")
        func longVersionsInTheWindow() async throws {
            let panel = try await Panel(showsBoard: true)
            defer { panel.close() }
            panel.window.showOutsideTheScreens()
            panel.window.setContentSize(NSSize(width: 900, height: 560))
            let lines = (1...400).map { "Line \($0) of a long text that needs more than one line in a small window" }.joined(separator: "\n")
            panel.model.edit(key) { $0.description = "Mine\n\(lines)\n" }
            try panel.write("Theirs\n\(lines)\n")
            await panel.model.flush()
            try #require(panel.model.conflicts[key]?.fields == [.description])
            await panel.settle()
            panel.state.comparedTask = key
            try #require(await panel.waits { panel.window.openSheet != nil }, "The question does not open")
            let sheet = try #require(panel.window.openSheet)
            for height in [560.0, 900, 560] {
                panel.window.setContentSize(NSSize(width: 900, height: height))
                await panel.settle()
                #expect(await panel.waits { sheet.frame.height <= height }, "The question is higher than the window")
                #expect(sheet.frame.height > 400 && sheet.frame.width <= 900)
                for name in ["Keep my version of the description", "Keep this version of the description"] {
                    let button = try #require(panel.frame(ofButton: name, in: sheet))
                    #expect(sheet.frame.contains(button), "The button is outside the question")
                }
            }
        }

        @Test("T10-67 VoiceOver can read the title and the message of an error", arguments: [nil, "Your answer was not saved"])
        func errorNote(_ title: String?) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            panel.window.contentView = NSHostingView(rootView: ErrorNote(title: title, message: "The disk is full."))
            panel.window.contentView?.layoutSubtreeIfNeeded()
            await panel.settle()
            #expect(panel.shownTexts().contains("The disk is full."), "The message is missing")
            if let title { #expect(panel.shownTexts().contains(title), "The title is missing") }
        }

        @Test("T10-67 VoiceOver can read why an answer or a change is not saved")
        func errorsOfTheApp() async throws {
            let panel = try await Panel(showsBoard: true)
            defer { panel.close() }
            try await makeConflict(in: panel)
            try panel.setReadOnly(true)
            defer { try? panel.setReadOnly(false) }
            panel.model.edit(key) { $0.title = "Typed" }
            await panel.model.flush()
            await panel.settle()
            let saveError = try #require(panel.model.saveError)
            #expect(panel.shownTexts().contains("Your last changes are not saved"))
            #expect(panel.shownTexts().contains(saveError), "The message about the save is missing")

            await show(in: panel)
            await panel.model.resolve(key, choosing: [.description: .mine])
            await panel.settle()
            let actionError = try #require(panel.model.actionError)
            #expect(panel.shownTexts().contains("Your answer was not saved"))
            #expect(panel.shownTexts().contains(actionError), "The message about the answer is missing")
        }

        @Test("T10-55 All rows of a question with four fields can be reached in the smallest window", arguments: [false, true])
        func fourFields(isLong: Bool) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            let places = [Place.title, .status, .priority, .description]
            if isLong {
                let lines = (1...200).map { "Line \($0) of a long text" }.joined(separator: "\n")
                panel.model.edit(key) { task in
                    for place in places { place.set(in: &task, isMine: true) }
                    task.description = "Mine\n\(lines)\n"
                }
                var theirs = BoardTask(id: "t1", title: "Alpha beta", status: "To Do")
                for place in places { place.set(in: &theirs, isMine: false) }
                theirs.description = "Theirs\n\(lines)\n"
                try panel.write(file: TaskFile.encode(theirs, over: nil))
                await panel.model.flush()
                try #require(panel.model.conflicts[key]?.fields == [.title, .status, .priority, .description])
            } else {
                try await makeConflict(in: panel, places)
            }
            await show(in: panel, height: 560)
            let content = try #require(panel.window.contentView)
            #expect(content.fittingSize.height <= 560, "The question is higher than the window")

            for place in places {
                for side in ["my", "this"] {
                    let name = "Keep \(side) version of the \(place.rawValue)"
                    try #require(panel.frame(ofButton: name) != nil, "There is no button “\(name)”")
                    #expect(await isReachable(name, in: panel), "“\(name)” cannot be reached")
                }
            }
        }

        private func isReachable(_ button: String, in panel: Panel) async -> Bool {
            func isShown() -> Bool {
                guard let frame = panel.frame(ofButton: button), panel.window.frame.contains(frame) else { return false }
                return scrolls(around: frame).allSatisfy { $0.contains(frame) }
            }
            func scrolls(around frame: NSRect) -> [NSRect] {
                outerScrolls(in: panel).map { panel.window.convertToScreen($0.contentView.convert($0.contentView.bounds, to: nil)) }
                    .filter { $0.minX <= frame.minX && $0.maxX >= frame.maxX }
            }
            if isShown() { return true }
            for scroll in outerScrolls(in: panel) {
                let last = (scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height
                for place in stride(from: 0, through: max(last, 0) + 20, by: 20) {
                    scroll.contentView.scroll(to: NSPoint(x: 0, y: min(place, max(last, 0))))
                    scroll.reflectScrolledClipView(scroll.contentView)
                    await panel.draws()
                    if isShown() { return true }
                }
            }
            return false
        }

        private func outerScrolls(in panel: Panel) -> [NSScrollView] {
            views(in: panel.window.contentView, NSScrollView.self).filter { scroll in
                !views(in: scroll.documentView, NSScrollView.self).isEmpty
            }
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
