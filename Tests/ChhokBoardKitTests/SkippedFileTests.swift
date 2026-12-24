@testable import ChhokBoardKit
import Foundation
import Testing

private struct SkippedFile: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let data: Data
}

private let skippedFiles = [
    SkippedFile(
        testDescription: "broken header",
        data: Data("---\ntitle: Task t1\nstatus: To Do\norder: 1000\n<<<<<<< HEAD\n---\n".utf8)
    ),
    SkippedFile(testDescription: "not UTF-8", data: Data("---\ntitle: Task t1\nstatus: To Do\norder: 1000\n---\n".utf8) + Data([0xFF, 0xFE])),
]

private struct OldStatusChange: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let result: String
    let run: @MainActor @Sendable (BoardModel) async throws -> Void
}

private let changes = [
    OldStatusChange(
        testDescription: "remove, same target", result: "Done",
        run: { try await $0.removeStatus("To Do", movingTasksTo: "Done", in: "home") }
    ),
    OldStatusChange(
        testDescription: "remove, different target", result: "In Progress",
        run: { try await $0.removeStatus("To Do", movingTasksTo: "In Progress", in: "home") }
    ),
    OldStatusChange(
        testDescription: "rename", result: "Next",
        run: { try await $0.renameStatus("To Do", to: "Next", in: "home") }
    ),
]

@MainActor
@Suite(.mainActorLimit, .timeLimit(.minutes(1))) struct SkippedFileTests {
    private let board = TemporaryBoard()
    private let key = TaskKey(project: "home", id: "t1")
    private let other = TaskKey(project: "home", id: "t2")

    private func text(_ status: String, title: String = "Task t1") -> String {
        "---\ntitle: \(title)\nstatus: \(status)\norder: 1000\n---\n"
    }

    private func expectDone(_ model: BoardModel, title: String = "Task t1") async throws {
        board.write("home/t1.md", text("To Do"))
        await model.flush()
        #expect(model.conflicts.isEmpty)
        #expect(!model.hasUnsavedEdits)
        #expect(model.saveError == nil)
        let task = try #require(try await BoardDisk(root: board.root).load().tasks[key])
        #expect(task.status == "Done")
        #expect(task.title == title)
        #expect(model.tasks[key] == task)
        #expect(!model.hasUnknownStatus(key))
    }

    @Test("T09-55 A move from a Status that is then removed or renamed is saved after the repair of the file",
          arguments: changes, skippedFiles)
    fileprivate func moveIsSavedAfterTheRepair(_ change: OldStatusChange, _ file: SkippedFile) async throws {
        let model = try await makeModel(board)
        board.write("home/t1.md", file.data)
        model.setStatus("Done", for: key)
        model.edit(key) { $0.title = "Mine" }
        try await change.run(model)
        #expect(model.tasks[key]?.status == "Done")
        #expect(model.tasks[other]?.status == change.result)
        #expect(board.read("home/t2.md").contains("status: \(change.result)\n"))
        try await expectDone(model, title: "Mine")
    }

    @Test("T09-55 A move from a Status that then goes away without a question is saved after the repair of the file",
          arguments: skippedFiles)
    fileprivate func moveOutOfAnEmptyStatus(_ file: SkippedFile) async throws {
        let model = try await makeModel(board)
        for id in ["t2", "t3"] { model.setStatus("In Progress", for: TaskKey(project: "home", id: id)) }
        await model.flush()
        board.write("home/t1.md", file.data)
        model.setStatus("Done", for: key)
        #expect(try await model.removeStatusIfEmpty("To Do", in: "home"))
        #expect(model.projects[0].statuses.map(\.name) == ["In Progress", "Done"])
        #expect(model.tasks[key]?.status == "Done")
        try await expectDone(model)
    }

    @Test("T09-55 A move of a Task whose file the disk changes at the same time is saved with no conflict",
          arguments: changes)
    fileprivate func moveDuringTheChange(_ change: OldStatusChange) async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        var work: Task<Void, any Error>?
        try await held.whileBusy {
            work = Task { try await change.run(model) }
            for _ in 0..<50 { await Task.yield() }
            model.setStatus("Done", for: key)
            model.edit(other) { $0.title = "Mine" }
        }
        try await #require(work).value
        await model.flush()
        #expect(model.conflicts.isEmpty)
        #expect(!model.hasUnsavedEdits)
        #expect(board.read("home/t1.md").contains("status: Done\n"))
        #expect(board.read("home/t2.md").contains("title: Mine\nstatus: \(change.result)\n"))
        #expect(model.tasks[key]?.status == "Done")
        #expect(model.tasks[other]?.status == change.result)
    }
}
