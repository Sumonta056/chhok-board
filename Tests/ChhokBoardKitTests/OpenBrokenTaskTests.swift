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
    Change(testDescription: "remove without a question", result: "In Progress") {
        for id in ["t2", "t3"] { $0.setStatus("In Progress", for: TaskKey(project: "home", id: id)) }
        let isRemoved = try await $0.removeStatusIfEmpty("To Do", in: "home")
        #expect(isRemoved)
    },
]

@MainActor
@Suite(.mainActorLimit, .timeLimit(.minutes(1))) struct OpenBrokenTaskTests {
    private let board = TemporaryBoard()
    private let key = TaskKey(project: "home", id: "t1")

    private func text(_ extra: String = "") -> String {
        "---\ntitle: Task t1\nstatus: To Do\norder: 1000\n\(extra)---\n\nText of the Agent\n"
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
