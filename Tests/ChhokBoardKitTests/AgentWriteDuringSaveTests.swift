@testable import ChhokBoardKit
import Foundation
import Testing

private let original = "---\ntitle: Task t1\nstatus: To Do\norder: 1000\n---\n"

private struct Edit: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let field: TaskField
    let line: String
    let mine: @Sendable (inout BoardTask) -> Void
    let isMine: @Sendable (BoardTask) -> Bool
    let agentText: String
    let isTheirs: @Sendable (BoardTask) -> Bool
}

private let edits = [
    Edit(
        testDescription: "title", field: .title, line: "title: Mine\n",
        mine: { $0.title = "Mine" }, isMine: { $0.title == "Mine" },
        agentText: original.replacingOccurrences(of: "Task t1", with: "Theirs"), isTheirs: { $0.title == "Theirs" }
    ),
    Edit(
        testDescription: "status", field: .status, line: "status: Done\n",
        mine: { $0.status = "Done" }, isMine: { $0.status == "Done" },
        agentText: original.replacingOccurrences(of: "To Do", with: "In Progress"),
        isTheirs: { $0.status == "In Progress" }
    ),
    Edit(
        testDescription: "description", field: .description, line: "\nMine\n",
        mine: { $0.description = "\nMine\n" }, isMine: { $0.description.contains("Mine") },
        agentText: original + "\nTheirs\n", isTheirs: { $0.description.contains("Theirs") }
    ),
]

@MainActor
@Suite(.mainActorLimit, .timeLimit(.minutes(5))) struct AgentWriteDuringSaveTests {
    private let board = TemporaryBoard()
    private let key = TaskKey(project: "home", id: "t1")

    private func flush(_ model: BoardModel, whileAnAgentWrites texts: [String]) async throws {
        let agent = AgentBetweenWrites(file: board.root.appending(path: "home/t1.md"), texts: texts)
        try await agent.whileActive { await model.flush() }
        try #require(agent.hasWritten, "The save did not call isWritableFile before each write")
    }

    private func expectSaved(_ model: BoardModel) {
        #expect(!model.hasUnsavedEdits)
        #expect(model.saveError == nil)
    }

    @Test("T10-22 A different field that an Agent writes between the read and the write stays, and the edit is saved",
          arguments: edits)
    fileprivate func differentField(_ edit: Edit) async throws {
        let model = try await makeModel(board)
        model.edit(key, edit.mine)
        let agentText = original.replacingOccurrences(of: "---\ntitle", with: "---\nowner: codex\npriority: high\ntitle")
        try await flush(model, whileAnAgentWrites: [agentText])

        let file = board.read("home/t1.md")
        #expect(file.contains(edit.line))
        #expect(file.contains("owner: codex\npriority: high\n"))
        let task = try #require(model.tasks[key])
        #expect(edit.isMine(task))
        #expect(task.priority == .high)
        #expect(model.conflicts.isEmpty)
        expectSaved(model)
    }

    @Test("T10-22 Two writes of an Agent during one save both stay, and the edit is saved")
    func twoWritesDuringOneSave() async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.title = "Mine" }
        let first = original.replacingOccurrences(of: "order", with: "priority: high\norder")
        try await flush(model, whileAnAgentWrites: [first, first + "\nText of the Agent\n"])

        #expect(board.read("home/t1.md")
            == "---\ntitle: Mine\nstatus: To Do\npriority: high\norder: 1000\n---\n\nText of the Agent\n")
        #expect(model.conflicts.isEmpty)
        expectSaved(model)
    }

    @Test("T10-23 The same field that an Agent writes between the read and the write is a conflict with both versions",
          arguments: edits)
    fileprivate func sameField(_ edit: Edit) async throws {
        let model = try await makeModel(board)
        model.edit(key, edit.mine)
        try await flush(model, whileAnAgentWrites: [edit.agentText])

        #expect(board.read("home/t1.md") == edit.agentText)
        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [edit.field])
        #expect(edit.isMine(conflict.mine))
        #expect(edit.isTheirs(conflict.theirs))
        #expect(conflict.mineText.contains(edit.line))
        #expect(edit.isTheirs(try #require(model.tasks[key])))
        expectSaved(model)
    }

    @Test("T10-23 A conflict in one field does not stop the save of a different field")
    func conflictInOneOfTwoFields() async throws {
        let model = try await makeModel(board)
        model.edit(key) {
            $0.title = "Mine"
            $0.priority = .high
        }
        try await flush(model, whileAnAgentWrites: [edits[0].agentText])

        let file = board.read("home/t1.md")
        #expect(file.contains("title: Theirs\n"))
        #expect(file.contains("priority: high\n"))
        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [.title])
        #expect(conflict.mine.title == "Mine")
        expectSaved(model)
    }

    @Test("T10-23 The same value from an Agent between the read and the write is no conflict")
    func sameValue() async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.title = "Mine" }
        let agentText = original.replacingOccurrences(of: "Task t1", with: "Mine") + "\nText of the Agent\n"
        try await flush(model, whileAnAgentWrites: [agentText])

        #expect(board.read("home/t1.md") == agentText)
        #expect(model.conflicts.isEmpty)
        expectSaved(model)
    }
}
