@testable import ChhokBoardKit
import Foundation
import Testing

private struct Change: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let result: String
    let run: @MainActor @Sendable (BoardModel) async throws -> Void
}

private let changes = [
    Change(testDescription: "rename", result: "Next") {
        try await $0.renameStatus("To Do", to: "Next", in: "home")
    },
    Change(testDescription: "two renames", result: "Later") {
        try await $0.renameStatus("To Do", to: "Next", in: "home")
        try await $0.renameStatus("Next", to: "Later", in: "home")
    },
    Change(testDescription: "remove with a target", result: "In Progress") {
        try await $0.removeStatus("To Do", movingTasksTo: "In Progress", in: "home")
    },
]

@MainActor
@Suite(.mainActorLimit, .timeLimit(.minutes(1))) struct OpenBrokenTaskTests {
    private let board = TemporaryBoard()
    private let key = TaskKey(project: "home", id: "t1")

    private func text(_ extra: String = "") -> String {
        "---\ntitle: Task t1\nstatus: To Do\norder: 1000\n\(extra)---\n\nText of the Agent\n"
    }

    private func modelWithABrokenTask(isOpen: Bool) async throws -> BoardModel {
        let model = try await makeModel(board)
        model.page = .project(key.project)
        for id in ["t2", "t3"] { model.setStatus("In Progress", for: TaskKey(project: "home", id: id)) }
        await model.flush()
        if isOpen { model.openTask = key }
        board.write("home/t1.md", text("<<<<<<< HEAD\n"))
        await model.reload()
        try #require((model.tasks[key] != nil) == isOpen)
        try #require(!model.hasUnsavedEdits)
        return model
    }

    @Test("T09-74 A Status with only the open Task and a broken file stays until the person selects a new Status, and the Task gets it after the repair",
          arguments: ["In Progress", "Done"])
    func removeTheStatusOfTheOpenTask(_ target: String) async throws {
        let model = try await modelWithABrokenTask(isOpen: true)
        let before = board.items()
        #expect(model.taskCount(of: "To Do", in: "home") == 1)
        let isRemoved = try await model.removeStatusIfEmpty("To Do", in: "home")
        #expect(!isRemoved, "The app does not ask")
        #expect(model.projects[0].statuses.map(\.name) == ["To Do", "In Progress", "Done"])
        #expect(model.taskCount(of: "To Do", in: "home") == 1)
        #expect(board.items() == before)
        guard !isRemoved else { return }

        try await model.removeStatus("To Do", movingTasksTo: target, in: "home")
        #expect(model.tasks[key]?.status == target)
        board.write("home/t1.md", text())
        await model.reload()
        await model.flush()
        await model.reload()
        #expect(model.tasks[key]?.status == target)
        #expect(!model.hasUnknownStatus(key))
        #expect(board.read("home/t1.md") == text().replacing("To Do", with: target))
        #expect(model.conflicts.isEmpty)
        #expect(!model.hasUnsavedEdits)
    }

    @Test("T09-22 T09-74 A broken file that the Board does not show does not stop the remove of an empty Status")
    func brokenFileThatIsNotShown() async throws {
        let model = try await modelWithABrokenTask(isOpen: false)
        let file = board.read("home/t1.md")
        #expect(model.taskCount(of: "To Do", in: "home") == 0)
        #expect(try await model.removeStatusIfEmpty("To Do", in: "home"))
        #expect(model.projects[0].statuses.map(\.name) == ["In Progress", "Done"])
        #expect(board.read("home/t1.md") == file)
        #expect(model.problems.map(\.path) == ["home/t1.md"])
    }

    @Test("T09-70 The open Task with a broken file gets the present Status, or the Status that the person selected, after the repair",
          arguments: changes, [nil, "Done"])
    fileprivate func editAfterTheChange(_ change: Change, _ selected: String?) async throws {
        let model = try await makeModel(board)
        model.page = .project(key.project)
        model.openTask = key
        board.write("home/t1.md", text("<<<<<<< HEAD\n"))
        await model.reload()
        try #require(model.tasks[key] != nil)
        try #require(!model.hasUnsavedEdits)

        try await change.run(model)
        #expect(model.openTask == key)
        #expect(model.tasks[key]?.status == change.result)
        if let selected { model.setStatus(selected, for: key) } else { model.edit(key) { $0.title = "Mine" } }
        board.write("home/t1.md", text())
        await model.flush()

        let title = selected == nil ? "Mine" : "Task t1"
        let status = selected ?? change.result
        let file = board.read("home/t1.md")
        #expect(file.contains("title: \(title)\nstatus: \(status)\n"))
        #expect(file.contains("Text of the Agent"))
        #expect(model.tasks[key]?.status == status)
        #expect(!model.hasUnknownStatus(key))
        #expect(model.conflicts.isEmpty)
        #expect(!model.hasUnsavedEdits)
        #expect(model.saveError == nil)
    }
}
