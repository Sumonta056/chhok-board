@testable import ChhokBoardKit
import Foundation
import Testing

private let fields = TaskField.allCases.filter { $0 != .order }

private enum Version: Int, Sendable { case mine, theirs, newest }

private func set(_ field: TaskField, to version: Version, in task: inout BoardTask) {
    let number = version.rawValue
    switch field {
    case .title: task.title = ["My title", "Their title", "Newest title"][number]
    case .status: task.status = ["Done", "In Progress", "To Do"][number]
    case .priority: task.priority = [.high, .low, .urgent][number]
    case .tags: task.tags = [["Mine"], ["Theirs", "Bug"], []][number]
    case .due: task.due = Due(day: Day("2027-01-0\(number + 1)")!, remind: .morning)
    case .checklist: task.checklist = [ChecklistItem(text: ["Mine", "Theirs", "Newest"][number], done: number == 1)]
    case .description: task.description = ["Mine\n", "Theirs\n", "Newest\n"][number]
    case .order: break
    }
}

private struct WriteFault: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let path: String
    let blocked: Int
    let free: Int
}

private let writeFaults = [
    WriteFault(testDescription: "read-only file", path: "home/t1.md", blocked: 0o444, free: 0o644),
    WriteFault(testDescription: "read-only folder", path: "home", blocked: 0o500, free: 0o755),
]

private enum Move: CaseIterable, Sendable {
    case drag, menu, arrow

    @MainActor func run(_ model: BoardModel, _ key: TaskKey) {
        switch self {
        case .drag: model.move(key, to: "Done", before: "t3")
        case .menu: model.setStatus("Done", for: key)
        case .arrow: model.nudge(key, .right)
        }
    }
}

@MainActor
@Suite(.serialized, .timeLimit(.minutes(2))) struct ConflictTests {
    private let board = TemporaryBoard()
    private let path = "home/t1.md"
    private let key = TaskKey(project: "home", id: "t1")

    private func onDisk(_ id: String = "t1") throws -> BoardTask {
        try TaskFile.decode(board.read("home/\(id).md"), id: id, defaultStatus: "To Do")
    }

    private func agentChanges(_ change: (inout BoardTask) -> Void) throws {
        var task = try onDisk()
        change(&task)
        board.write(path, try TaskFile.encode(task, over: board.read(path)))
    }

    private func modelWithConflict(in fields: [TaskField] = [.description], disk: BoardDisk? = nil) async throws -> BoardModel {
        let model = try await makeModel(board, disk: disk)
        try agentChanges { task in
            for field in fields { set(field, to: .theirs, in: &task) }
        }
        model.edit(key) { task in for field in fields { set(field, to: .mine, in: &task) } }
        await model.flush()
        try #require(model.conflicts[key]?.fields == TaskField.allCases.filter(fields.contains))
        try #require(!model.hasUnsavedEdits)
        return model
    }

    private func expectAnswered(_ model: BoardModel) throws {
        #expect(model.conflicts[key] == nil)
        #expect(!model.hasUnsavedEdits)
        #expect(!model.hasUnfinishedWork)
        #expect(model.actionError == nil && model.saveError == nil)
        #expect(try model.tasks[key] == onDisk())
    }

    @Test("T10-12 The selected version of the person is on disk, and all other fields stay", arguments: fields)
    fileprivate func choosesMine(_ field: TaskField) async throws {
        let model = try await modelWithConflict(in: [field])
        var expected = try onDisk()
        set(field, to: .mine, in: &expected)
        await model.resolve(key, choosing: [field: .mine])

        #expect(try onDisk() == expected)
        try expectAnswered(model)
        let after = board.items()
        await model.flush()
        await model.reload()
        #expect(board.items() == after)
        try expectAnswered(model)
        model.edit(key) { set(field, to: .newest, in: &$0) }
        await model.flush()
        set(field, to: .newest, in: &expected)
        #expect(try onDisk() == expected, "The field stays locked")
    }

    @Test("T10-12 The app has unfinished work until the answer is on disk, and an edit during the answer is saved")
    func answerIsUnfinishedWork() async throws {
        let held = HeldDisk(board)
        let model = try await modelWithConflict(disk: held.disk)
        var answer: Task<Void, Never>?
        var finish: Task<String, Never>?
        try await held.whileBusy {
            answer = Task { await model.resolve(key, choosing: [.description: .mine]) }
            for _ in 0..<50 { await Task.yield() }
            #expect(model.hasUnfinishedWork, "The app can close before the answer is saved")
            model.edit(key) { $0.title = "Typed" }
            finish = Task {
                await model.finishWork()
                return board.read(path)
            }
            for _ in 0..<50 { await Task.yield() }
        }
        await answer?.value
        let atTheEnd = try #require(await finish?.value)
        #expect(atTheEnd.contains("Mine\n") && atTheEnd.contains("title: Typed\n"))
        try expectAnswered(model)
        #expect(try onDisk().title == "Typed")
        #expect(try onDisk().description == "Mine\n")
    }

    @Test("T10-12 A move in the same column while the answer is written does not change the selected Status", arguments: [Side.mine, .theirs])
    func moveDuringTheAnswer(_ side: Side) async throws {
        let held = HeldDisk(board)
        let model = try await modelWithConflict(in: [.status], disk: held.disk)
        board.write("home/t5.md", "---\ntitle: Task t5\nstatus: In Progress\norder: 5000\n---\n")
        await model.reload()
        let order = model.tasks[key]?.order
        var answer: Task<Void, Never>?
        try await held.whileBusy {
            answer = Task { await model.resolve(key, choosing: [.status: side]) }
            for _ in 0..<50 { await Task.yield() }
            model.move(key, to: "In Progress", before: nil)
        }
        await answer?.value
        let status = side == .mine ? "Done" : "In Progress"
        #expect(model.tasks[key]?.status == status)
        await model.flush()
        #expect(try onDisk().status == status)
        #expect(try onDisk().order != order, "The move is lost")
        try expectAnswered(model)
    }

    @Test("T10-12 Two quick answers are one answer")
    func twoQuickAnswers() async throws {
        let model = try await modelWithConflict()
        async let first: Void = model.resolve(key, choosing: [.description: .mine])
        async let second: Void = model.resolve(key, choosing: [.description: .mine])
        _ = await (first, second)
        #expect(try onDisk().description == "Mine\n")
        try expectAnswered(model)
    }

    @Test("T10-12 An unsaved edit of a different field is saved together with the answer", arguments: [Side.mine, .theirs])
    func unsavedEditStays(_ side: Side) async throws {
        let model = try await modelWithConflict()
        model.edit(key) { $0.title = "Typed" }
        await model.resolve(key, choosing: [.description: side])
        await model.flush()
        #expect(try onDisk().title == "Typed")
        #expect(try onDisk().description == (side == .mine ? "Mine\n" : "Theirs\n"))
        try expectAnswered(model)
    }

    @Test("T10-13 The version on disk changes no file", arguments: [[TaskField.description], fields])
    func choosesTheirs(_ fields: [TaskField]) async throws {
        let model = try await modelWithConflict(in: fields)
        let before = board.items()
        await model.resolve(key, choosing: Dictionary(uniqueKeysWithValues: fields.map { ($0, .theirs) }))
        #expect(board.items() == before)
        try expectAnswered(model)
        await model.flush()
        #expect(board.items() == before)
    }

    @Test("T10-14 Each field has its selected version", arguments: [Side.mine, .theirs])
    func differentChoices(_ first: Side) async throws {
        let model = try await modelWithConflict(in: [.title, .description])
        await model.resolve(key, choosing: [.title: first, .description: first == .mine ? .theirs : .mine])
        #expect(try onDisk().title == (first == .mine ? "My title" : "Their title"))
        #expect(try onDisk().description == (first == .mine ? "Theirs\n" : "Mine\n"))
        try expectAnswered(model)
    }

    @Test("T10-14 A field without a choice stays in the conflict with both versions", arguments: [Side.mine, .theirs])
    func partOfTheChoices(_ side: Side) async throws {
        let model = try await modelWithConflict(in: [.title, .description])
        await model.resolve(key, choosing: [.title: side])
        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [.description])
        #expect(conflict.mine.description == "Mine\n" && conflict.theirs.description == "Theirs\n")
        #expect(try onDisk().title == (side == .mine ? "My title" : "Their title"))
        #expect(try onDisk().description == "Theirs\n")

        await model.resolve(key, choosing: [.description: .mine])
        #expect(try onDisk().title == (side == .mine ? "My title" : "Their title"))
        #expect(try onDisk().description == "Mine\n")
        try expectAnswered(model)
    }

    @Test("T10-14 An answer without a field of the conflict changes nothing", arguments: [[:], [TaskField.title: Side.mine]])
    func noFieldOfTheConflict(_ choices: [TaskField: Side]) async throws {
        let model = try await modelWithConflict()
        try agentChanges { $0.title = "New title" }
        let before = board.items(), conflict = model.conflicts[key]
        await model.resolve(key, choosing: choices)
        #expect(board.items() == before)
        #expect(model.conflicts[key]?.mine == conflict?.mine)
        #expect(model.conflicts[key]?.fields == [.description])
        await model.resolve(TaskKey(project: "home", id: "t2"), choosing: [.title: .mine])
        #expect(board.items() == before)
    }

    @Test("T10-15 A change of an Agent in a third field during the question stays",
          arguments: [Side.mine, .theirs], [false, true])
    func aLaterAgentChangeStays(_ side: Side, isReloaded: Bool) async throws {
        let model = try await modelWithConflict()
        try agentChanges {
            $0.status = "In Progress"
            $0.checklist = [ChecklistItem(text: "New", done: true)]
        }
        if isReloaded { await model.reload() }
        await model.resolve(key, choosing: [.description: side])
        let task = try onDisk()
        #expect(task.status == "In Progress")
        #expect(task.checklist == [ChecklistItem(text: "New", done: true)])
        #expect(task.description == (side == .mine ? "Mine\n" : "Theirs\n"))
        try expectAnswered(model)
    }

    @Test("T10-15 A change of an Agent in a third field between the read and the write of the answer stays")
    func agentWritesDuringTheAnswer() async throws {
        let model = try await modelWithConflict()
        let text = board.read(path).replacingOccurrences(of: "status: To Do", with: "status: In Progress")
        let agent = AgentBetweenWrites(file: board.root.appending(path: path), texts: [text])
        try await agent.whileActive { await model.resolve(key, choosing: [.description: .mine]) }
        try #require(agent.hasWritten)
        #expect(try onDisk().status == "In Progress")
        #expect(try onDisk().description == "Mine\n")
        try expectAnswered(model)
    }

    @Test("T10-17 The selected version is written when the file is removed during the question",
          arguments: [Side.mine, .theirs], [false, true])
    func fileIsRemoved(_ side: Side, isReloaded: Bool) async throws {
        let model = try await modelWithConflict(in: [.title, .description])
        try FileManager.default.removeItem(at: board.root.appending(path: path))
        if isReloaded { await model.reload() }
        #expect(model.conflicts[key]?.fields == [.title, .description])
        await model.resolve(key, choosing: [.title: .theirs, .description: side])
        #expect(try onDisk().title == "Their title")
        #expect(try onDisk().description == (side == .mine ? "Mine\n" : "Theirs\n"))
        #expect(try onDisk().status == "To Do")
        #expect(try onDisk().order == 1000)
        try expectAnswered(model)
    }

    @Test("T10-17 A removed Project folder gives an error, and the conflict stays", arguments: [false, true])
    func projectIsRemoved(isReloaded: Bool) async throws {
        let model = try await modelWithConflict()
        try FileManager.default.removeItem(at: board.root.appending(path: "home"))
        if isReloaded { await model.reload() }
        await model.resolve(key, choosing: [.description: .mine])
        #expect(model.actionError?.isEmpty == false)
        #expect(model.conflicts[key]?.mine.description == "Mine\n")
        #expect(board.names(in: "") == guideFiles)
    }

    @Test("T10-50 The version on disk is the newest text of the Agent after a reload", arguments: fields)
    fileprivate func newestVersion(_ field: TaskField) async throws {
        let model = try await modelWithConflict(in: [field])
        let mine = try #require(model.conflicts[key]).mine
        try agentChanges { set(field, to: .newest, in: &$0) }
        await model.reload()
        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [field])
        #expect(try TaskMerge.same(field, conflict.theirs, onDisk()))
        #expect(TaskMerge.same(field, conflict.mine, mine))

        let before = board.items()
        await model.resolve(key, choosing: [field: .theirs])
        #expect(board.items() == before)
        try expectAnswered(model)
    }

    @Test("T10-50 The conflict ends when the Agent writes the text of the person", arguments: ["Mine", "Mine\n", "Mine\r\nSecond  \n\n"])
    func sameText(_ text: String) async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.description = text }
        try agentChanges { $0.description = "Theirs\n" }
        await model.flush()
        let conflict = try #require(model.conflicts[key])
        board.write(path, conflict.mineText)
        await model.reload()
        #expect(model.conflicts[key] == nil)
        let before = board.items()
        await model.resolve(key, choosing: [.description: .mine])
        #expect(board.items() == before)
        model.edit(key) { $0.description = "Next\n" }
        await model.flush()
        #expect(try onDisk().description == "Next\n")
        try expectAnswered(model)
    }

    @Test("T10-50 Only the field with the same text leaves the conflict")
    func sameTextInOneField() async throws {
        let model = try await modelWithConflict(in: [.title, .description])
        try agentChanges { $0.title = "My title" }
        await model.reload()
        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [.description])
        #expect(conflict.mine.description == "Mine\n" && conflict.theirs.description == "Theirs\n")
    }

    @Test("T10-50 A broken file keeps the conflict and its last versions")
    func brokenFileDuringTheQuestion() async throws {
        let model = try await modelWithConflict()
        let conflict = model.conflicts[key]
        board.write(path, "broken")
        await model.reload()
        #expect(model.conflicts[key] == conflict)
    }

    @Test("T10-51 A broken file gives an error, the conflict stays, and no file changes",
          arguments: [Side.mine, .theirs], [false, true])
    func brokenFile(_ side: Side, isReloaded: Bool) async throws {
        let model = try await modelWithConflict()
        let correct = board.read(path), conflict = model.conflicts[key]
        board.write(path, "broken")
        if isReloaded { await model.reload() }
        let before = board.items()
        await model.resolve(key, choosing: [.description: side])
        #expect(model.actionError?.isEmpty == false)
        #expect(model.conflicts[key] == conflict)
        await model.flush()
        await model.reload()
        #expect(board.items() == before)
        #expect(!model.hasUnsavedEdits)

        board.write(path, correct)
        await model.reload()
        #expect(board.read(path) == correct, "The app writes an answer that gave an error")
        await model.resolve(key, choosing: [.description: side])
        #expect(try onDisk().description == (side == .mine ? "Mine\n" : "Theirs\n"))
        try expectAnswered(model)
    }

    @Test("T10-52 A write that fails gives an error, and the version of the person is not lost", arguments: writeFaults)
    fileprivate func writeFails(_ fault: WriteFault) async throws {
        let model = try await modelWithConflict()
        let before = board.read(path)
        board.setPermissions(fault.blocked, of: fault.path)
        await model.resolve(key, choosing: [.description: .mine])
        #expect(model.actionError?.isEmpty == false)
        #expect(model.conflicts[key]?.fields == [.description])
        #expect(model.conflicts[key]?.mine.description == "Mine\n")
        #expect(board.read(path) == before)

        board.setPermissions(fault.free, of: fault.path)
        await model.resolve(key, choosing: [.description: .mine])
        #expect(try onDisk().description == "Mine\n")
        try expectAnswered(model)
    }

    @Test("T10-53 An edit does not change a field in a conflict, and the other fields of the same edit are saved", arguments: fields)
    fileprivate func lockedField(_ field: TaskField) async throws {
        let model = try await modelWithConflict(in: [field])
        let conflict = model.conflicts[key]
        var expected = try onDisk()
        let others = fields.filter { $0 != field }
        for other in others { set(other, to: .mine, in: &expected) }
        model.edit(key) { task in for field in fields { set(field, to: .mine, in: &task) } }
        #expect(model.tasks[key] == expected)
        await model.flush()
        #expect(try onDisk() == expected)
        #expect(model.conflicts[key]?.fields == [field])
        #expect(model.conflicts[key].map { TaskMerge.same(field, $0.mine, conflict!.mine) } == true)
    }

    @Test("T10-53 The due date and the reminder are locked together")
    func lockedReminder() async throws {
        let model = try await makeModel(board)
        model.setDue(Day("2027-01-01"), for: key)
        await model.flush()
        model.setRemind(ClockTime("10:00")!, for: key)
        try agentChanges { $0.due?.remind = ClockTime("11:00")! }
        await model.flush()
        try #require(model.conflicts[key]?.fields == [.due])
        let before = board.items()
        model.setRemind(ClockTime("12:00")!, for: key)
        model.setDue(Day("2027-01-09"), for: key)
        model.setDue(nil, for: key)
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        #expect(board.items() == before)
        #expect(model.tasks[key]?.due == Due(day: Day("2027-01-01")!, remind: ClockTime("11:00")!))
    }

    @Test("T10-54 A move to a different Status changes nothing while the Status is in a conflict", arguments: Move.allCases)
    fileprivate func moveDuringAConflict(_ move: Move) async throws {
        let model = try await modelWithConflict(in: [.status])
        for id in ["t2", "t3"] { model.setStatus("Done", for: TaskKey(project: "home", id: id)) }
        await model.flush()
        let conflict = model.conflicts, tasks = model.tasks, before = board.items()
        move.run(model, key)
        #expect(model.tasks == tasks)
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        #expect(board.items() == before)
        #expect(model.conflicts == conflict)
    }

    @Test("T10-54 A move in the same column and a conflict in a different field do not stop the move")
    func otherMoves() async throws {
        let model = try await modelWithConflict(in: [.status])
        model.setStatus("In Progress", for: TaskKey(project: "home", id: "t2"))
        await model.flush()
        let last = model.columns(of: "home")[1].tasks.map(\.id)
        try #require(last.count == 2)
        model.move(TaskKey(project: "home", id: last[1]), to: "In Progress", before: last[0])
        model.move(key, to: "In Progress", before: last[0] == "t1" ? nil : last[0])
        await model.flush()
        #expect(model.conflicts[key]?.fields == [.status])
        #expect(try onDisk().status == "In Progress")

        let second = TaskKey(project: "home", id: "t3")
        model.edit(second) { $0.description = "Mine\n" }
        board.write("home/t3.md", board.read("home/t3.md") + "\nTheirs\n")
        await model.flush()
        try #require(model.conflicts[second]?.fields == [.description])
        model.move(second, to: "Done", before: nil)
        await model.flush()
        #expect(try onDisk("t3").status == "Done")
        #expect(model.conflicts[second]?.mine.description == "Mine\n")
    }

    @Test("T10-58 A Status that an Agent removed from the Project gives an error, and the conflict stays",
          arguments: [[TaskField.status], [.status, .description]], [false, true])
    func removedStatus(_ fields: [TaskField], isReloaded: Bool) async throws {
        let model = try await modelWithConflict(in: fields)
        board.write("home/project.md", "---\nname: Home\nstatuses:\n  - To Do\n  - In Progress\n---\n")
        if isReloaded { await model.reload() }
        let before = board.items()
        await model.resolve(key, choosing: Dictionary(uniqueKeysWithValues: fields.map { ($0, .mine) }))
        #expect(model.actionError?.isEmpty == false)
        #expect(model.conflicts[key]?.fields == TaskField.allCases.filter(fields.contains))
        #expect(model.conflicts[key]?.mine.status == "Done")
        #expect(model.conflicts[key]?.theirs.status == "In Progress")
        await model.flush()
        await model.reload()
        #expect(board.items() == before)
        #expect(!model.hasUnsavedEdits)

        board.write("home/project.md", "---\nname: Home\n---\n")
        await model.reload()
        await model.resolve(key, choosing: Dictionary(uniqueKeysWithValues: fields.map { ($0, .mine) }))
        #expect(try onDisk().status == "Done")
        try expectAnswered(model)
    }

    @Test("T10-58 The Status on disk and the other fields can be selected after an Agent removed the Status of the person")
    func otherChoicesAfterTheRemove() async throws {
        let model = try await modelWithConflict(in: [.status, .description])
        board.write("home/project.md", "---\nname: Home\nstatuses:\n  - To Do\n  - In Progress\n---\n")
        await model.reload()
        await model.resolve(key, choosing: [.description: .mine])
        #expect(try onDisk().description == "Mine\n")
        #expect(model.conflicts[key]?.fields == [.status])
        await model.resolve(key, choosing: [.status: .theirs])
        #expect(try onDisk().status == "In Progress")
        try expectAnswered(model)
    }

    @Test("T10-60 The question shows the Status of the file, also when the Project does not have it, and the answer gives this Status",
          arguments: [["Review"], ["In Progress", "Review"], ["Review", "Testing"], ["In Progress", "Review", "To Do"]],
          [Side.mine, .theirs])
    func unknownStatusOfAnAgent(_ statuses: [String], _ side: Side) async throws {
        let model = try await makeModel(board)
        model.setStatus("Done", for: key)
        for (number, status) in statuses.enumerated() {
            try agentChanges { $0.status = status }
            if number == 0 { await model.flush() }
            await model.reload()
            try #require(model.conflicts[key]?.fields == [.status])
            #expect(model.conflicts[key]?.theirs.status == status, "The question shows a different Status than the file")
            #expect(model.tasks[key]?.status == status)
        }
        #expect(model.conflicts[key]?.mine.status == "Done")

        let last = try #require(statuses.last), before = board.items()
        await model.resolve(key, choosing: [.status: side])
        #expect(try onDisk().status == (side == .mine ? "Done" : last))
        #expect(model.hasUnknownStatus(key) == (side == .theirs && last != "To Do"))
        if side == .theirs { #expect(board.items() == before) }
        try expectAnswered(model)
    }

    @Test("T10-75 The answer writes the Status of the question when an Agent uses the old name and removes the new name from the Project",
          arguments: [false, true])
    func newNameIsNotInTheProject(isRemoved: Bool) async throws {
        let model = try await makeModel(board)
        if isRemoved {
            try await model.removeStatus("In Progress", movingTasksTo: "To Do", in: "home")
        } else {
            try await model.renameStatus("In Progress", to: "Doing", in: "home")
        }
        model.setStatus("Done", for: key)
        try agentChanges { $0.status = "In Progress" }
        let first = isRemoved ? "Later" : "To Do"
        board.write("home/project.md", "---\nname: Home\nstatuses:\n  - \(first)\n  - Done\n---\n")
        await model.flush()
        await model.reload()
        let conflict = try #require(model.conflicts[key])
        try #require(conflict.fields == [.status])
        #expect(conflict.theirs.status == "In Progress")
        let before = board.items()
        await model.resolve(key, choosing: [.status: .theirs])
        #expect(try onDisk().status == conflict.theirs.status, "The file has a different Status than the question")
        #expect(board.items() == before)
        #expect(model.hasUnknownStatus(key))
        try expectAnswered(model)
    }

    @Test("T10-64 A saved Title is in the new file when the file is removed during the question",
          arguments: [Side.mine, .theirs], [(false, false), (false, true), (true, false), (true, true)])
    func savedTitleStays(_ side: Side, _ time: (isTypedDuringTheQuestion: Bool, isReloaded: Bool)) async throws {
        let model = try await makeModel(board)
        if !time.isTypedDuringTheQuestion { model.edit(key) { $0.title = "Saved title" } }
        model.edit(key) { $0.description = "Mine\n" }
        try agentChanges { $0.description = "Theirs\n" }
        await model.flush()
        if time.isTypedDuringTheQuestion {
            model.edit(key) { $0.title = "Saved title" }
            await model.flush()
        }
        try #require(model.conflicts[key]?.fields == [.description])
        try #require(try onDisk().title == "Saved title")

        try FileManager.default.removeItem(at: board.root.appending(path: path))
        if time.isReloaded { await model.reload() }
        await model.resolve(key, choosing: [.description: side])
        #expect(try onDisk().title == "Saved title", "The new file has the old Title")
        #expect(try onDisk().description == (side == .mine ? "Mine\n" : "Theirs\n"))
        #expect(try onDisk().order == 1000)
        try expectAnswered(model)
    }

    @Test("T10-19 The names of the fields in a conflict are one short text")
    func fieldNames() async throws {
        let names: [([TaskField], String)] = [
            ([.description], "the description"), ([.due], "the due date"),
            ([.title, .description], "the title and the description"),
            ([.title, .status, .tags], "the title, the status and the tags"),
            ([.priority, .checklist], "the priority and the checklist"),
        ]
        let task = BoardTask(id: "t1", title: "A", status: "To Do")
        for (fields, text) in names {
            #expect(TaskConflict(key: key, mine: task, theirs: task, fields: fields, mineText: "").fieldNames == text)
        }
    }
}

@MainActor
@Suite(.serialized, .timeLimit(.minutes(2))) struct ConflictHistoryTests {
    private let board = TemporaryBoard()
    private let fake = FakeGit()
    private let path = "home/t1.md"
    private let key = TaskKey(project: "home", id: "t1")

    private func text(_ description: String) -> String {
        "---\ntitle: Task t1\nstatus: To Do\norder: 1000\n---\n\n\(description)\n"
    }

    private func modelWithConflict() async throws -> BoardModel {
        board.write("home/project.md", "---\nname: Home\n---\n")
        board.write(path, text("First"))
        let never = HistoryTimes(quiet: .seconds(3600), longest: .seconds(3600))
        let model = BoardModel(
            disk: BoardDisk(root: board.root), saveDelay: .seconds(60), history: fake.history(of: board),
            historyTimes: never, changes: silentWatch
        )
        await model.start()
        model.edit(key) { $0.description = "Mine\n" }
        board.write(path, text("Theirs 1"))
        await model.flush()
        try #require(model.conflicts[key]?.fields == [.description])
        await model.finishWork()
        return model
    }

    private func expectInTheHistory(_ texts: [String]) throws {
        let log = try git(board.root, "log", "-p", "--format=", "--", path)
        for text in texts { #expect(log.contains("+\(text)\n") || log.hasSuffix("+\(text)"), "“\(text)” is not in the history") }
    }

    @Test("T10-16 All versions are in the history when the Agent changes the field again during the question",
          arguments: [Side.mine, .theirs], [false, true])
    func agentChangesTheFieldAgain(_ side: Side, isReloaded: Bool) async throws {
        let model = try await modelWithConflict()
        board.write(path, text("Theirs 2"))
        if isReloaded { await model.reload() }
        await model.resolve(key, choosing: [.description: side])
        #expect(board.read(path) == text(side == .mine ? "Mine" : "Theirs 2"))
        #expect(model.conflicts[key] == nil)
        await model.finishWork()
        #expect(!model.hasUnfinishedWork)
        try expectInTheHistory(side == .mine ? ["Mine", "Theirs 1", "Theirs 2"] : ["Mine", "Theirs 1"])
        if side == .theirs { #expect(board.read(path) == text("Theirs 2")) }
    }

    @Test("T10-16 No text is lost when the Agent changes the field between the read and the write of the answer")
    func agentWritesDuringTheAnswer() async throws {
        let model = try await modelWithConflict()
        let agent = AgentBetweenWrites(file: board.root.appending(path: path), texts: [text("Theirs 3")])
        try await agent.whileActive { await model.resolve(key, choosing: [.description: .mine]) }
        try #require(agent.hasWritten)
        await model.finishWork()
        if model.conflicts[key] == nil {
            #expect(board.read(path) == text("Mine"))
            try expectInTheHistory(["Mine", "Theirs 1", "Theirs 3"])
        } else {
            #expect(board.read(path) == text("Theirs 3"))
            #expect(model.conflicts[key]?.mine.description == "Mine\n")
        }
    }

    @Test("T10-72 The last commit has the text on disk after an answer replaces a text of an Agent", arguments: [false, true])
    func lastCommitAfterAnAnswer(isReloaded: Bool) async throws {
        let model = try await modelWithConflict()
        board.write(path, text("Theirs 2"))
        if isReloaded { await model.reload() }
        await model.resolve(key, choosing: [.description: .mine])
        await model.finishWork()
        #expect(!model.hasUnfinishedWork)
        try expectInTheHistory(["Theirs 2"])
        #expect(board.read(path) == text("Mine"))
        #expect(String(decoding: try gitData(board.root, ["show", "HEAD:\(path)"]), as: UTF8.self) == text("Mine"))
    }

    @Test("T10-16 The answer does not wait for git, and the replaced text is in the history later")
    func gitDoesNotAnswer() async throws {
        let model = try await modelWithConflict()
        fake.hold("add")
        board.write(path, text("Theirs 2"))
        await model.resolve(key, choosing: [.description: .mine])
        #expect(board.read(path) == text("Mine"))
        #expect(model.conflicts[key] == nil)
        #expect(!fake.calls.suffix(1).contains("commit"))
        #expect(model.hasUnfinishedWork, "The app can close before the replaced text is in the history")
        try fake.release("add")
        await model.finishWork()
        try expectInTheHistory(["Mine", "Theirs 1", "Theirs 2"])
    }
}
