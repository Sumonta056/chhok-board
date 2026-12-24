@testable import ChhokBoardKit
import Foundation
import Testing

private struct Change: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let run: @MainActor @Sendable (BoardModel) async throws -> Void
}

private let removeWithTarget = Change(testDescription: "remove with a target") {
    try await $0.removeStatus("To Do", movingTasksTo: "In Progress", in: "home")
}

private let removes = [
    Change(testDescription: "remove without a question") {
        let isRemoved = try await $0.removeStatusIfEmpty("To Do", in: "home")
        #expect(isRemoved)
    },
    removeWithTarget,
]

private let writes = [
    Change(testDescription: "rename") { try await $0.renameStatus("To Do", to: "Next", in: "home") },
    removeWithTarget,
]

private let agentStatuses = ["In Progress", "Review"]

@MainActor
@Suite(.mainActorLimit, .timeLimit(.minutes(1))) struct AgentConflictTests {
    private let board = TemporaryBoard()
    private let key = TaskKey(project: "home", id: "t1")

    private func text(_ status: String, extra: String = "") -> String {
        "---\ntitle: Task t1\nstatus: \(status)\norder: 1000\n\(extra)---\n\nText of the Agent\n"
    }

    private func modelWithReview(_ disk: BoardDisk? = nil) async throws -> BoardModel {
        let model = try await makeModel(board, disk: disk)
        try await model.editProject("home") { try $0.addStatus("Review") }
        return model
    }

    private func moveTheOthers(_ model: BoardModel) async {
        for id in ["t2", "t3"] { model.setStatus("In Progress", for: TaskKey(project: "home", id: id)) }
        await model.flush()
    }

    private func run(
        _ change: Change, on model: BoardModel, _ held: HeldDisk, whileThePerson edit: () -> Void
    ) async throws {
        var work: Task<Void, any Error>?
        try await held.whileBusy {
            work = Task { try await change.run(model) }
            for _ in 0..<50 { await Task.yield() }
            edit()
        }
        try await #require(work).value
    }

    private func expectTitleIsSaved(status: String) {
        let file = board.read("home/t1.md")
        #expect(file.contains("title: Mine\nstatus: \(status)\n"))
        #expect(file.contains("Text of the Agent"))
    }

    private func expectConflict(_ model: BoardModel, theirs: String) throws {
        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [.status])
        #expect(conflict.mine.status == "Done")
        #expect(conflict.theirs.status == theirs)
        #expect(model.tasks[key]?.status == theirs)
        #expect(!model.hasUnsavedEdits)
        #expect(model.saveError == nil)
    }

    @Test("T09-61 A move of an Agent in a broken file and a move of the person are a conflict after the old Status is removed",
          arguments: removes, agentStatuses)
    fileprivate func bothMoveBeforeTheRemove(_ remove: Change, _ status: String) async throws {
        let model = try await modelWithReview()
        await moveTheOthers(model)
        board.write("home/t1.md", text(status, extra: "<<<<<<< HEAD\n"))
        model.setStatus("Done", for: key)
        try await remove.run(model)
        #expect(model.tasks[key]?.status == "Done")
        board.write("home/t1.md", text(status))
        await model.flush()

        #expect(board.read("home/t1.md") == text(status))
        try expectConflict(model, theirs: status)
    }

    @Test("T09-61 A move of an Agent in a correct file and a move of the person during the remove are a conflict",
          arguments: removes, agentStatuses)
    fileprivate func personMovesDuringTheRemove(_ remove: Change, _ status: String) async throws {
        let held = HeldDisk(board)
        let model = try await modelWithReview(held.disk)
        await moveTheOthers(model)
        board.write("home/t1.md", text(status))
        try await run(remove, on: model, held) { model.setStatus("Done", for: key) }
        await model.flush()

        #expect(board.read("home/t1.md") == text(status))
        try expectConflict(model, theirs: status)
    }

    @Test("T09-63 A move after the remove is a conflict when the Agent selected the target in a broken file")
    func personMovesAfterTheRemove() async throws {
        let model = try await modelWithReview()
        board.write("home/t1.md", text("In Progress", extra: "<<<<<<< HEAD\n"))
        model.edit(key) { $0.title = "Mine" }
        try await removeWithTarget.run(model)
        model.setStatus("Done", for: key)
        board.write("home/t1.md", text("In Progress"))
        await model.flush()

        expectTitleIsSaved(status: "In Progress")
        try expectConflict(model, theirs: "In Progress")
    }

    @Test("T09-63 A move after the remove is a conflict when the Agent selected the target in a correct file and the person edited the title during the remove",
          arguments: removes)
    fileprivate func personMovesAfterAnEditDuringTheRemove(_ remove: Change) async throws {
        let held = HeldDisk(board)
        let model = try await modelWithReview(held.disk)
        await moveTheOthers(model)
        board.write("home/t1.md", text("In Progress"))
        try await run(remove, on: model, held) { model.edit(key) { $0.title = "Mine" } }
        try #require(model.hasUnsavedEdits)
        model.setStatus("Done", for: key)
        await model.flush()

        expectTitleIsSaved(status: "In Progress")
        try expectConflict(model, theirs: "In Progress")
    }

    @Test("T09-55 T09-63 A move after the remove is saved with no conflict when the repair has the removed Status")
    func moveAfterTheRemoveIsSaved() async throws {
        let model = try await modelWithReview()
        board.write("home/t1.md", text("To Do", extra: "<<<<<<< HEAD\n"))
        model.edit(key) { $0.title = "Mine" }
        try await removeWithTarget.run(model)
        model.setStatus("Done", for: key)
        board.write("home/t1.md", text("To Do"))
        await model.flush()

        expectTitleIsSaved(status: "Done")
        #expect(model.tasks[key]?.status == "Done")
        #expect(model.conflicts.isEmpty)
        #expect(!model.hasUnsavedEdits)
    }

    @Test("T09-64 The name of a removed Status that a new Status has now is a conflict with a move of the person",
          arguments: removes)
    fileprivate func newStatusHasTheNameOfTheRemoved(_ remove: Change) async throws {
        let model = try await modelWithReview()
        await moveTheOthers(model)
        board.write("home/t1.md", text("To Do", extra: "<<<<<<< HEAD\n"))
        model.setStatus("Done", for: key)
        try await remove.run(model)
        try await model.editProject("home") { try $0.addStatus("To Do") }
        board.write("home/t1.md", text("To Do"))
        await model.flush()

        #expect(board.read("home/t1.md") == text("To Do"))
        try expectConflict(model, theirs: "To Do")
        #expect(!model.hasUnknownStatus(key))
    }

    @Test("T09-62 After the app wrote the new Status in a file, a different Status or the old name from an Agent is a conflict with a move of the person",
          arguments: writes, ["Review", "To Do"])
    fileprivate func agentWritesAfterTheApp(_ change: Change, _ status: String) async throws {
        let held = HeldDisk(board)
        let model = try await modelWithReview(held.disk)
        try await run(change, on: model, held) { model.edit(key) { $0.title = "Mine" } }
        try #require(!board.read("home/t1.md").contains("status: To Do\n"))
        try #require(model.hasUnsavedEdits)
        model.setStatus("Done", for: key)
        board.write("home/t1.md", text(status))
        await model.flush()

        let file = board.read("home/t1.md")
        #expect(file.contains("title: Mine\nstatus: \(status)\n"))
        #expect(file.contains("Text of the Agent"))
        try expectConflict(model, theirs: status)
    }
}
