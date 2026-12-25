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

private let project = """
---
name: Home
statuses:
  - To Do | blue
  - In Progress | amber
  - Done | green | closed
---

Notes of the person

"""

private struct ProjectEdit: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let old: String
    let new: String
    let run: @MainActor @Sendable (BoardModel) async throws -> Void
}

private let taskChanges = [
    ProjectEdit(testDescription: "rename", old: "To Do", new: "Next") {
        try await $0.renameStatus("To Do", to: "Next", in: "home")
    },
    ProjectEdit(testDescription: "remove", old: "To Do", new: "In Progress") {
        try await $0.removeStatus("To Do", movingTasksTo: "In Progress", in: "home")
    },
]

private let projectEdits = [
    ProjectEdit(testDescription: "color", old: "- To Do | blue", new: "- To Do | pink") {
        try await $0.editProject("home") { $0.setColor(.pink, for: "To Do") }
    },
    ProjectEdit(testDescription: "color of a row", old: "- To Do | blue", new: "- To Do | pink") { model in
        try await model.editStatus(model.statusID(of: "To Do", in: "home")) { $0.setColor(.pink, for: $1) }
    },
    ProjectEdit(testDescription: "rename", old: "- To Do | blue", new: "- Next | blue") {
        try await $0.renameStatus("To Do", to: "Next", in: "home")
    },
    ProjectEdit(testDescription: "remove", old: "  - To Do | blue\n", new: "") {
        try await $0.removeStatus("To Do", movingTasksTo: "In Progress", in: "home")
    },
    ProjectEdit(testDescription: "remove without a question", old: "  - In Progress | amber\n", new: "") {
        let isRemoved = try await $0.removeStatusIfEmpty("In Progress", in: "home")
        #expect(isRemoved)
    },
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

    private func change(
        _ model: BoardModel, _ edit: ProjectEdit, whileAnAgentWrites texts: [String], to file: String
    ) async throws {
        let agent = AgentBetweenWrites(file: board.root.appending(path: "home/\(file).md"), texts: texts)
        try await agent.whileActive { try await edit.run(model) }
        try #require(agent.hasWritten, "The change did not call isWritableFile before each write")
    }

    @Test("T10-30 The text that an Agent writes in a Task file during a rename or a remove stays, and the Task gets the new Status",
          arguments: taskChanges, [1, 2])
    fileprivate func agentWritesATaskDuringAStatusChange(_ edit: ProjectEdit, _ count: Int) async throws {
        let model = try await makeModel(board)
        let first = original.replacingOccurrences(of: "Task t1", with: "Theirs")
        let texts = Array([first, first + "\nText of the Agent\n"].prefix(count))
        try await change(model, edit, whileAnAgentWrites: texts, to: "t1")

        #expect(board.read("home/t1.md") == texts[count - 1].replacingOccurrences(of: edit.old, with: edit.new))
        #expect(model.tasks[key]?.title == "Theirs")
        #expect(model.tasks[key]?.status == edit.new)
        #expect(model.conflicts.isEmpty)
        expectSaved(model)
    }

    @Test("T10-30 A different Status that an Agent writes in a Task file during a rename or a remove stays",
          arguments: taskChanges)
    fileprivate func agentMovesATaskDuringAStatusChange(_ edit: ProjectEdit) async throws {
        let model = try await makeModel(board)
        let agentText = original.replacingOccurrences(of: "To Do", with: "Done")
        try await change(model, edit, whileAnAgentWrites: [agentText], to: "t1")
        await model.flush()

        #expect(board.read("home/t1.md") == agentText)
        #expect(model.tasks[key]?.status == "Done")
        #expect(model.conflicts.isEmpty)
        expectSaved(model)
    }

    @Test("T10-31 A change of an Agent in the Project file between the read and the write stays, and the edit is saved",
          arguments: projectEdits)
    fileprivate func agentWritesTheProject(_ edit: ProjectEdit) async throws {
        let model = try await makeModel(board)
        board.write("home/project.md", project)
        await model.reload()
        let agentText = project
            .replacingOccurrences(of: "name: Home", with: "name: Name of the Agent")
            .replacingOccurrences(of: "  - Done |", with: "  - Review | teal\n  - Done |")
            + "Notes of the Agent\n"
        try await change(model, edit, whileAnAgentWrites: [agentText], to: "project")

        #expect(board.read("home/project.md") == agentText.replacingOccurrences(of: edit.old, with: edit.new))
        #expect(model.projects.first?.name == "Name of the Agent")
        #expect(model.projects.first?.statuses.contains { $0.name == "Review" } == true)
    }

    @Test("T10-32 A broken file that an Agent writes between the read and the write stays with an error, and the edit is saved after a repair")
    func agentWritesABrokenFile() async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.title = "Mine" }
        let broken = original.replacingOccurrences(of: "order: 1000\n", with: "order: 1000\n<<<<<<< HEAD\n")
        try await flush(model, whileAnAgentWrites: [broken])

        #expect(board.read("home/t1.md") == broken)
        #expect(model.saveError?.isEmpty == false)
        #expect(model.hasUnsavedEdits)
        #expect(model.tasks[key]?.title == "Mine")

        board.write("home/t1.md", original + "\nText of the Agent\n")
        await model.flush()
        #expect(board.read("home/t1.md")
            == original.replacingOccurrences(of: "Task t1", with: "Mine") + "\nText of the Agent\n")
        #expect(model.conflicts.isEmpty)
        expectSaved(model)
    }

    private func flush(_ model: BoardModel, whileAnAgentRemoves removal: AgentBetweenWrites.Removal) async throws {
        let agent = AgentBetweenWrites(file: board.root.appending(path: "home/t1.md"), removing: removal)
        try await agent.whileActive { await model.flush() }
        try #require(agent.hasWritten, "The save did not call isWritableFile before its write")
    }

    @Test("T10-33 The app writes the file again when an Agent removes it between the read and the write of an edit",
          arguments: AgentBetweenWrites.Removal.allCases)
    func agentRemovesTheFile(_ removal: AgentBetweenWrites.Removal) async throws {
        let model = try await makeModel(board)
        model.edit(key) {
            $0.title = "Mine"
            $0.order = 7000
        }
        try await flush(model, whileAnAgentRemoves: removal)

        let file = board.read("home/t1.md")
        for line in ["title: Mine\n", "status: To Do\n", "order: 7000\n"] { #expect(file.contains(line)) }
        #expect(model.tasks[key]?.title == "Mine")
        #expect(model.conflicts.isEmpty)
        expectSaved(model)
    }

    @Test("T10-33 The app does not write the file again when an Agent removes it during the save of only an order",
          arguments: AgentBetweenWrites.Removal.allCases)
    func agentRemovesTheFileOfAMovedTask(_ removal: AgentBetweenWrites.Removal) async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.order = 7000 }
        try await flush(model, whileAnAgentRemoves: removal)

        #expect(!board.names(in: "home").contains("t1.md"))
        #expect(model.tasks[key] == nil)
        #expect(model.conflicts.isEmpty)
        expectSaved(model)
    }
}
