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

private struct Sequence: Sendable, CustomTestStringConvertible {
    let result: String
    let change: Change

    var testDescription: String { change.testDescription }
}

private let sequences = [
    Sequence(result: "Review", change: Change(testDescription: "two removes") {
        try await removeWithTarget.run($0)
        try await $0.removeStatus("In Progress", movingTasksTo: "Review", in: "home")
    }),
    Sequence(result: "Doing", change: Change(testDescription: "remove, then a new name for the target") {
        try await removeWithTarget.run($0)
        try await $0.renameStatus("In Progress", to: "Doing", in: "home")
    }),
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

    private func breakFile(_ status: String) {
        board.write("home/t1.md", text(status, extra: "<<<<<<< HEAD\n"))
    }

    private func saveWhile(_ held: HeldDisk, _ model: BoardModel, thePerson edit: () async -> Void) async throws {
        var save: Task<Void, Never>?
        try await held.whileBusy {
            save = Task { await model.flush() }
            for _ in 0..<50 { await Task.yield() }
            await edit()
        }
        await save?.value
        await model.flush()
    }

    private func expectSaved(_ model: BoardModel, status: String) {
        expectTitleIsSaved(status: status)
        #expect(model.tasks[key]?.status == status)
        #expect(model.conflicts.isEmpty)
        #expect(!model.hasUnsavedEdits)
        #expect(model.saveError == nil)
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

    @Test("T09-65 A move during the save after a remove is a conflict with a Status of the Agent, and is saved over the removed Status",
          arguments: ["In Progress", "To Do"])
    func personMovesDuringTheSave(_ status: String) async throws {
        let held = HeldDisk(board)
        let model = try await modelWithReview(held.disk)
        breakFile(status)
        model.edit(key) { $0.title = "Mine" }
        try await removeWithTarget.run(model)
        board.write("home/t1.md", text(status))
        try await saveWhile(held, model) { model.setStatus("Done", for: key) }

        if status == "To Do" {
            expectSaved(model, status: "Done")
        } else {
            expectTitleIsSaved(status: status)
            try expectConflict(model, theirs: status)
        }
    }

    @Test("T09-66 After two changes of the Statuses, a broken file without a move of the person gets the last correct Status",
          arguments: sequences, ["To Do", "In Progress"])
    fileprivate func sequenceWithoutAMove(_ sequence: Sequence, _ status: String) async throws {
        let model = try await modelWithReview()
        breakFile(status)
        model.edit(key) { $0.title = "Mine" }
        try await sequence.change.run(model)
        board.write("home/t1.md", text(status))
        await model.flush()

        expectSaved(model, status: sequence.result)
    }

    @Test("T09-66 After two changes of the Statuses, a Status that the Agent selected is a conflict with a move of the person",
          arguments: sequences, [false, true])
    fileprivate func sequenceWithAMove(_ sequence: Sequence, _ isMovedFirst: Bool) async throws {
        for status in ["In Progress", sequence.result] {
            let model = try await modelWithReview()
            breakFile(status)
            model.edit(key) { $0.title = "Mine" }
            if isMovedFirst { model.setStatus("Done", for: key) }
            try await sequence.change.run(model)
            if !isMovedFirst { model.setStatus("Done", for: key) }
            board.write("home/t1.md", text(status))
            await model.flush()

            expectTitleIsSaved(status: status)
            try expectConflict(model, theirs: status)
        }
    }

    @Test("T09-66 After two changes of the Statuses, a move of the person is saved when the repair has the first Status",
          arguments: sequences, [false, true])
    fileprivate func sequenceWithAMoveAndTheFirstStatus(_ sequence: Sequence, _ isMovedFirst: Bool) async throws {
        let model = try await modelWithReview()
        breakFile("To Do")
        model.edit(key) { $0.title = "Mine" }
        if isMovedFirst { model.setStatus("Done", for: key) }
        try await sequence.change.run(model)
        if !isMovedFirst { model.setStatus("Done", for: key) }
        board.write("home/t1.md", text("To Do"))
        await model.flush()

        expectSaved(model, status: "Done")
    }

    @Test("T09-67 A third Status that the person selects while a conflict starts is the version of the person",
          arguments: [false, true])
    func thirdStatusDuringTheConflict(_ isRemoved: Bool) async throws {
        let held = HeldDisk(board)
        let model = try await modelWithReview(held.disk)
        breakFile("Review")
        model.edit(key) { $0.title = "Mine" }
        model.setStatus("In Progress", for: key)
        if isRemoved { try await model.removeStatus("To Do", movingTasksTo: "Done", in: "home") }
        board.write("home/t1.md", text("Review"))
        try await saveWhile(held, model) { model.setStatus("Done", for: key) }

        expectTitleIsSaved(status: "Review")
        try expectConflict(model, theirs: "Review")
    }

    @Test("T09-68 An old name that an Agent writes after the app stays when the person edits only the title",
          arguments: writes, [false, true])
    fileprivate func oldNameStaysWithATitleEdit(_ change: Change, _ isDuringTheChange: Bool) async throws {
        let held = HeldDisk(board)
        let model = try await modelWithReview(held.disk)
        try await run(change, on: model, held) {
            if isDuringTheChange { model.edit(key) { $0.title = "Mine" } }
        }
        try #require(!board.read("home/t1.md").contains("status: To Do\n"))
        if !isDuringTheChange { model.edit(key) { $0.title = "Mine" } }
        try #require(model.hasUnsavedEdits)
        board.write("home/t1.md", text("To Do"))
        await model.flush()

        expectSaved(model, status: "To Do")
        #expect(model.hasUnknownStatus(key))
    }

    @Test("T09-69 A move after more text in the title is saved when the save before it brought a Status of an Agent",
          arguments: ["To Do", "Done"])
    func moveAfterTheSaveBringsAStatus(_ status: String) async throws {
        let held = HeldDisk(board)
        let model = try await modelWithReview(held.disk)
        model.edit(key) { $0.title = "Draft" }
        board.write("home/t1.md", text("Review"))
        var next: Task<Void, any Error>?
        try await saveWhile(held, model) {
            next = Task {
                try await held.whileBusy {
                    for _ in 0..<100_000 where model.drafts[key]?.base.status != "Review" { await Task.yield() }
                    #expect(model.drafts[key]?.base.status == "Review")
                    #expect(model.tasks[key]?.status == "Review")
                    model.setStatus(status, for: key)
                }
            }
            for _ in 0..<50 { await Task.yield() }
            model.edit(key) { $0.title = "Mine" }
        }
        try await #require(next).value

        expectSaved(model, status: status)
    }

    @Test("T09-69 After a move and a move back, a Status of an Agent stays with no conflict")
    func moveAndBackBeforeTheAgentWrites() async throws {
        let model = try await modelWithReview()
        model.edit(key) { $0.title = "Mine" }
        model.setStatus("Done", for: key)
        model.setStatus("To Do", for: key)
        board.write("home/t1.md", text("Review"))
        await model.flush()

        expectSaved(model, status: "Review")
    }

    @Test("T09-69 After a move and a move back, a removed file does not come back")
    func moveAndBackBeforeTheAgentRemoves() async throws {
        let model = try await modelWithReview()
        model.setStatus("Done", for: key)
        model.setStatus("To Do", for: key)
        try #require(model.hasUnsavedEdits)
        try FileManager.default.removeItem(at: board.root.appending(path: "home/t1.md"))
        await model.flush()

        #expect(!board.names(in: "home").contains("t1.md"))
        #expect(model.tasks[key] == nil)
        #expect(!model.hasUnsavedEdits)
    }

    @Test("T09-69 A new selection during the save is saved when the person and the Agent selected the same Status before")
    func newSelectionAfterTheSameSelection() async throws {
        let held = HeldDisk(board)
        let model = try await modelWithReview(held.disk)
        model.edit(key) { $0.title = "Mine" }
        model.setStatus("Done", for: key)
        board.write("home/t1.md", text("Done"))
        try await saveWhile(held, model) { model.setStatus("Review", for: key) }

        expectSaved(model, status: "Review")
    }
}
