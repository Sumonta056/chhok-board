@testable import ChhokBoardKit
import Foundation
import Testing

private struct StatusChange: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let result: String
    let run: @MainActor @Sendable (BoardModel) async throws -> Void
}

private let changesWithTasks = [
    StatusChange(
        testDescription: "rename", result: "Next",
        run: { try await $0.renameStatus("To Do", to: "Next", in: "home") }
    ),
    StatusChange(
        testDescription: "two renames", result: "Later",
        run: {
            try await $0.renameStatus("To Do", to: "Next", in: "home")
            try await $0.renameStatus("Next", to: "Later", in: "home")
        }
    ),
    StatusChange(
        testDescription: "remove", result: "In Progress",
        run: { try await $0.removeStatus("To Do", movingTasksTo: "In Progress", in: "home") }
    ),
]

private let changesDuringAnEdit = changesWithTasks + [
    StatusChange(
        testDescription: "remove without a question", result: "In Progress",
        run: {
            let isRemoved = try await $0.removeStatusIfEmpty("To Do", in: "home")
            #expect(isRemoved)
        }
    ),
]

private let selectedChanges = [
    StatusChange(
        testDescription: "rename", result: "Doing",
        run: { try await $0.renameStatus("In Progress", to: "Doing", in: "home") }
    ),
    StatusChange(
        testDescription: "remove", result: "Done",
        run: { try await $0.removeStatus("In Progress", movingTasksTo: "Done", in: "home") }
    ),
]

private struct RowEdit: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let line: String
    let run: @MainActor @Sendable (BoardModel, StatusID) async throws -> Void
}

private let rowEdits = [
    RowEdit(testDescription: "color", line: "| pink", run: { model, row in
        try await model.editStatus(row) { $0.setColor(.pink, for: $1) }
    }),
    RowEdit(testDescription: "close", line: "| blue | closed", run: { model, row in
        try await model.editStatus(row) { try $0.setClosed(true, for: $1) }
    }),
]

@MainActor
@Suite(.mainActorLimit, .timeLimit(.minutes(1))) struct AgentStatusTests {
    private let board = TemporaryBoard()
    private let key = TaskKey(project: "home", id: "t1")
    private let other = TaskKey(project: "home", id: "t2")

    private func text(_ id: String, title: String? = nil, status: String, extra: String = "") -> String {
        "---\ntitle: \(title ?? "Task \(id)")\nstatus: \(status)\norder: \(id.dropFirst())000\n\(extra)---\n"
    }

    private func breakFile(_ id: String) {
        board.write("home/\(id).md", text(id, status: "To Do", extra: "<<<<<<< HEAD\n"))
    }

    private func modelWithABrokenFile(title: String? = nil) async throws -> BoardModel {
        let model = try await makeModel(board)
        breakFile("t1")
        if let title { model.edit(key) { $0.title = title } }
        return model
    }

    private func removeFile(_ id: String) throws {
        try FileManager.default.removeItem(at: board.root.appending(path: "home/\(id).md"))
    }

    private func writeProject(_ statuses: String...) {
        board.write("home/project.md", "---\nname: Home\nstatuses:\n" + statuses.map { "  - \($0)\n" }.joined() + "---\n")
    }

    private func statuses() async throws -> [String] {
        let project = try #require(try await BoardDisk(root: board.root).load().projects.first)
        return project.statuses.map { "\($0.name) | \($0.color.rawValue)\($0.closed ? " | closed" : "")" }
    }

    private func run(
        _ change: StatusChange, on model: BoardModel, _ held: HeldDisk, whileThePerson edit: () -> Void
    ) async throws {
        var work: Task<Void, any Error>?
        try await held.whileBusy {
            work = Task { try await change.run(model) }
            for _ in 0..<50 { await Task.yield() }
            edit()
        }
        try await #require(work).value
    }

    private func expectSaved(_ model: BoardModel) {
        #expect(model.conflicts.isEmpty)
        #expect(!model.hasUnsavedEdits)
        #expect(model.saveError == nil)
    }

    private func expectReadableError(_ action: () async throws -> Void) async {
        do {
            try await action()
            Issue.record("The edit of a Status that is gone gives no error")
        } catch {
            let message = error.localizedDescription
            #expect(!message.isEmpty && !["ChhokBoardKit", "DiskError", "StatusError"].contains { message.contains($0) })
        }
    }

    @Test("T09-57 A broken file that an Agent removes after a rename or a remove comes back only for a real edit",
          arguments: changesWithTasks)
    fileprivate func fileRemovedAfterTheChange(_ change: StatusChange) async throws {
        let model = try await makeModel(board)
        breakFile("t1")
        breakFile("t2")
        model.edit(key) { $0.order = 5000 }
        model.edit(other) { $0.title = "Mine" }
        try await change.run(model)
        try removeFile("t1")
        try removeFile("t2")
        await model.flush()

        #expect(!board.names(in: "home").contains("t1.md"))
        #expect(model.tasks[key] == nil)
        try #require(board.names(in: "home").contains("t2.md"))
        #expect(board.read("home/t2.md").contains("title: Mine\nstatus: \(change.result)\n"))
        #expect(model.tasks[other]?.status == change.result)
        expectSaved(model)
    }

    @Test("T09-57 A Task that an Agent removed before a rename or a remove, and that the person edits during it, comes back only for a real edit",
          arguments: changesDuringAnEdit)
    fileprivate func fileRemovedBeforeTheChange(_ change: StatusChange) async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        try removeFile("t1")
        try removeFile("t2")
        board.write("home/t3.md", text("t3", status: "Done"))
        try await run(change, on: model, held) {
            model.edit(key) { $0.order = 5000 }
            model.edit(other) { $0.title = "Mine" }
        }
        await model.flush()

        #expect(!board.names(in: "home").contains("t1.md"))
        #expect(model.tasks[key] == nil)
        try #require(board.names(in: "home").contains("t2.md"))
        #expect(board.read("home/t2.md").contains("title: Mine\nstatus: \(change.result)\n"))
        #expect(!model.hasUnknownStatus(other))
        expectSaved(model)
    }

    @Test("T09-58 The Status that an Agent gave a Task stays when the person edits the Task during a rename or a remove",
          arguments: changesDuringAnEdit)
    fileprivate func agentMovedTheTaskBeforeTheChange(_ change: StatusChange) async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        for id in ["t1", "t2", "t3"] { board.write("home/\(id).md", text(id, status: "Done")) }
        try await run(change, on: model, held) { model.edit(key) { $0.title = "Mine" } }
        await model.flush()

        #expect(board.read("home/t1.md") == text("t1", title: "Mine", status: "Done"))
        #expect(board.read("home/t2.md") == text("t2", status: "Done"))
        #expect(model.tasks[key]?.title == "Mine")
        #expect(model.tasks[key]?.status == "Done")
        expectSaved(model)
    }

    @Test("T09-58 The Status that an Agent gives a broken file with its repair after a rename or a remove stays",
          arguments: changesWithTasks)
    fileprivate func agentMovesTheTaskWithTheRepair(_ change: StatusChange) async throws {
        let model = try await makeModel(board)
        breakFile("t1")
        model.edit(key) { $0.title = "Mine" }
        try await change.run(model)
        board.write("home/t1.md", text("t1", status: "Done"))
        await model.flush()

        #expect(board.read("home/t1.md") == text("t1", title: "Mine", status: "Done"))
        #expect(model.tasks[key]?.status == "Done")
        expectSaved(model)
    }

    @Test("T09-58 The Status that an Agent gave a read-only file before a rename or a remove stays",
          arguments: changesWithTasks)
    fileprivate func agentMovedAReadOnlyTask(_ change: StatusChange) async throws {
        let model = try await makeModel(board)
        board.write("home/t1.md", text("t1", status: "Done"))
        board.setPermissions(0o444, of: "home/t1.md")
        model.edit(key) { $0.title = "Mine" }
        try await change.run(model)
        #expect(model.hasUnsavedEdits)
        board.setPermissions(0o644, of: "home/t1.md")
        await model.flush()

        #expect(board.read("home/t1.md") == text("t1", title: "Mine", status: "Done"))
        #expect(model.tasks[key]?.status == "Done")
        expectSaved(model)
    }

    @Test("T09-59 A broken file that is repaired with the old Status gets the new Status and the title",
          arguments: changesWithTasks, [false, true])
    fileprivate func repairWithTheOldStatus(_ change: StatusChange, _ isEditedAfterTheChange: Bool) async throws {
        let model = try await makeModel(board)
        breakFile("t1")
        model.edit(key) { $0.title = isEditedAfterTheChange ? "Draft" : "Mine" }
        try await change.run(model)
        if isEditedAfterTheChange { model.edit(key) { $0.title = "Mine" } }
        board.write("home/t1.md", text("t1", status: "To Do"))
        await model.flush()

        #expect(board.read("home/t1.md") == text("t1", title: "Mine", status: change.result))
        #expect(model.tasks[key]?.status == change.result)
        #expect(!model.hasUnknownStatus(key))
        expectSaved(model)
    }

    @Test("T09-55 A move to a Status that is then renamed or removed is saved after the repair or the remove of the file",
          arguments: selectedChanges, [false, true])
    fileprivate func selectedStatusChanges(_ change: StatusChange, _ isRemoved: Bool) async throws {
        let model = try await makeModel(board)
        breakFile("t1")
        model.setStatus("In Progress", for: key)
        try await change.run(model)
        #expect(model.tasks[key]?.status == change.result)
        if isRemoved { try removeFile("t1") } else { board.write("home/t1.md", text("t1", status: "To Do")) }
        await model.flush()

        try #require(board.names(in: "home").contains("t1.md"))
        #expect(board.read("home/t1.md").contains("title: Task t1\nstatus: \(change.result)\n"))
        #expect(model.tasks[key]?.status == change.result)
        expectSaved(model)
    }

    @Test("T09-55 A move of the person and a different move of an Agent are still a conflict after a rename of the selected Status")
    func realConflictStays() async throws {
        let model = try await makeModel(board)
        breakFile("t1")
        model.setStatus("In Progress", for: key)
        try await selectedChanges[0].run(model)
        board.write("home/t1.md", text("t1", status: "Done"))
        await model.flush()

        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [.status])
        #expect(conflict.mine.status == "Doing")
        #expect(conflict.theirs.status == "Done")
        #expect(board.read("home/t1.md").contains("status: Done\n"))
    }

    @Test("T09-59 After two renames a broken file gets the last name, whichever of the names its repair has",
          arguments: ["To Do", "Next", "Later"])
    func repairWithEachName(_ name: String) async throws {
        let model = try await modelWithABrokenFile(title: "Mine")
        try await changesWithTasks[1].run(model)
        board.write("home/t1.md", text("t1", status: name))
        await model.flush()

        #expect(board.read("home/t1.md") == text("t1", title: "Mine", status: "Later"))
        #expect(model.tasks[key]?.status == "Later")
        expectSaved(model)
    }

    @Test("T09-59 A repair that has the title of the person but the old Status still gets the new Status",
          arguments: changesWithTasks)
    fileprivate func repairWithTheSameTitle(_ change: StatusChange) async throws {
        let model = try await modelWithABrokenFile(title: "Mine")
        try await change.run(model)
        board.write("home/t1.md", text("t1", title: "Mine", status: "To Do"))
        await model.flush()

        #expect(board.read("home/t1.md") == text("t1", title: "Mine", status: change.result))
        #expect(model.tasks[key]?.status == change.result)
        expectSaved(model)
    }

    @Test("T09-55 T09-59 After a rename and a rename back, a broken file gets the first name, or the Status that the person selected",
          arguments: ["To Do", "Next"], [false, true])
    func renameBack(_ name: String, _ isMoved: Bool) async throws {
        let model = try await modelWithABrokenFile(title: "Mine")
        if isMoved { model.setStatus("Done", for: key) }
        try await model.renameStatus("To Do", to: "Next", in: "home")
        try await model.renameStatus("Next", to: "To Do", in: "home")
        board.write("home/t1.md", text("t1", status: name))
        await model.flush()

        let status = isMoved ? "Done" : "To Do"
        #expect(board.read("home/t1.md").contains("title: Mine\nstatus: \(status)\n"))
        #expect(model.tasks[key]?.status == status)
        expectSaved(model)
    }

    @Test("T09-58 An old name that a new Status has now means the new Status")
    func newStatusHasTheOldName() async throws {
        let model = try await modelWithABrokenFile(title: "Mine")
        try await model.renameStatus("To Do", to: "Next", in: "home")
        try await model.editProject("home") { try $0.addStatus("To Do") }
        board.write("home/t1.md", text("t1", status: "To Do"))
        await model.flush()

        #expect(board.read("home/t1.md") == text("t1", title: "Mine", status: "To Do"))
        #expect(model.tasks[key]?.status == "To Do")
        #expect(!model.hasUnknownStatus(key))
        expectSaved(model)
    }

    @Test("T09-58 An old name that a new Status has now is a conflict when the person also moved the Task")
    func newStatusHasTheOldNameAfterAMove() async throws {
        let model = try await modelWithABrokenFile(title: "Mine")
        model.setStatus("Done", for: key)
        try await model.renameStatus("To Do", to: "Next", in: "home")
        try await model.editProject("home") { try $0.addStatus("To Do") }
        board.write("home/t1.md", text("t1", status: "To Do"))
        await model.flush()

        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [.status])
        #expect(conflict.mine.status == "Done")
        #expect(conflict.theirs.status == "To Do")
        #expect(board.read("home/t1.md").contains("title: Mine\nstatus: To Do\n"))
    }

    @Test("T09-55 T09-57 A move to the Status that then takes the Tasks of the removed Status is saved after the repair or the remove of the file",
          arguments: [false, true])
    func moveToTheTargetOfTheRemove(_ isRemoved: Bool) async throws {
        let model = try await modelWithABrokenFile()
        model.setStatus("Done", for: key)
        try await model.removeStatus("To Do", movingTasksTo: "Done", in: "home")
        if isRemoved { try removeFile("t1") } else { board.write("home/t1.md", text("t1", status: "To Do")) }
        await model.flush()

        try #require(board.names(in: "home").contains("t1.md"))
        #expect(board.read("home/t1.md").contains("title: Task t1\nstatus: Done\n"))
        #expect(model.tasks[key]?.status == "Done")
        expectSaved(model)
    }

    @Test("T09-55 A second move after a move to the target during a remove is saved with no conflict")
    func moveAgainAfterTheRemove() async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        let remove = StatusChange(testDescription: "remove", result: "Done") {
            try await $0.removeStatus("To Do", movingTasksTo: "Done", in: "home")
        }
        try await run(remove, on: model, held) { model.setStatus("Done", for: key) }
        model.setStatus("In Progress", for: key)
        await model.flush()

        #expect(board.read("home/t1.md").contains("status: In Progress\n"))
        #expect(model.tasks[key]?.status == "In Progress")
        expectSaved(model)
    }

    @Test("T09-59 After the save, the old name in a file is an unknown Status again, and the app does not change it")
    func oldNameAfterTheSave() async throws {
        let model = try await modelWithABrokenFile(title: "Mine")
        try await model.renameStatus("To Do", to: "Next", in: "home")
        board.write("home/t1.md", text("t1", status: "To Do"))
        await model.flush()
        try #require(board.read("home/t1.md") == text("t1", title: "Mine", status: "Next"))

        model.edit(key) { $0.title = "Again" }
        board.write("home/t1.md", text("t1", title: "Mine", status: "To Do"))
        await model.flush()
        #expect(board.read("home/t1.md") == text("t1", title: "Again", status: "To Do"))
        #expect(model.hasUnknownStatus(key))
        expectSaved(model)
    }

    @Test("T09-60 An edit of a row that an Agent renamed before the reload is an error, and the next edit of the new row works",
          arguments: rowEdits)
    fileprivate func agentRenamesTheRow(_ edit: RowEdit) async throws {
        let model = try await makeModel(board)
        let row = model.statusID(of: "To Do", in: "home")
        writeProject("Later | blue", "In Progress | amber", "Done | green | closed")
        let project = board.read("home/project.md")
        await expectReadableError { try await edit.run(model, row) }
        #expect(board.read("home/project.md") == project)

        try await edit.run(model, model.statusID(of: "Later", in: "home"))
        #expect(try await statuses() == ["Later \(edit.line)", "In Progress | amber", "Done | green | closed"])
    }

    @Test("T09-60 An edit of a renamed row does not change the Status to which an Agent gave its old name",
          arguments: rowEdits, [false, true])
    fileprivate func differentStatusHasTheOldName(_ edit: RowEdit, _ isRenamedAgain: Bool) async throws {
        let model = try await makeModel(board)
        let row = model.statusID(of: "To Do", in: "home")
        try await model.renameStatus("To Do", to: "Next", in: "home")
        let name = isRenamedAgain ? "Later" : "Next"
        writeProject("\(name) | blue", "To Do | amber", "Done | green | closed")
        let project = board.read("home/project.md")
        if isRenamedAgain {
            await expectReadableError { try await edit.run(model, row) }
            #expect(board.read("home/project.md") == project)
        } else {
            try await edit.run(model, row)
            #expect(try await statuses() == ["Next \(edit.line)", "To Do | amber", "Done | green | closed"])
        }
    }

    @Test("T09-60 An edit that waits behind a rename goes to the renamed row", arguments: rowEdits)
    fileprivate func editBehindARename(_ edit: RowEdit) async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        let row = model.statusID(of: "To Do", in: "home")
        var next: Task<Void, any Error>?
        try await run(changesWithTasks[0], on: model, held) {
            next = Task { try await edit.run(model, row) }
        }
        try await #require(next).value
        #expect(try await statuses() == ["Next \(edit.line)", "In Progress | amber", "Done | green | closed"])
    }
}
