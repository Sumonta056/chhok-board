import ChhokBoardKit
import Foundation
import Testing

private struct StatusChange: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let status: String
    let statuses: [String]
    let run: @MainActor @Sendable (BoardModel) async throws -> Void
}

private let statusChanges = [
    StatusChange(
        testDescription: "rename", status: "Next", statuses: ["Next", "In Progress", "Done"],
        run: { try await $0.renameStatus("To Do", to: "Next", in: "home") }
    ),
    StatusChange(
        testDescription: "remove", status: "Done", statuses: ["In Progress", "Done"],
        run: { try await $0.removeStatus("To Do", movingTasksTo: "Done", in: "home") }
    ),
]

@MainActor
@Suite(.mainActorLimit, .timeLimit(.minutes(1))) struct BoardModelStatusTests {
    private let board = TemporaryBoard()
    private let key = TaskKey(project: "home", id: "t1")

    private func text(_ id: String, title: String? = nil, status: String) -> String {
        "---\ntitle: \(title ?? "Task \(id)")\nstatus: \(status)\norder: \(id.dropFirst())000\n---\n"
    }

    private func cards(_ model: BoardModel) -> [String: [String]] {
        Dictionary(uniqueKeysWithValues: model.columns(of: "home").map { ($0.status.name, $0.tasks.map(\.id)) })
    }

    private func names(_ model: BoardModel) -> [String] {
        model.columns(of: "home").map(\.status.name)
    }

    private func onDisk() async throws -> BoardProject {
        try #require(try await BoardDisk(root: board.root).load().projects.first)
    }

    @Test("T09-04 A rename keeps an unsaved edit")
    func renameStatusKeepsUnsavedEdits() async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.title = "Mine" }
        try await model.renameStatus("To Do", to: "Next", in: "home")
        await model.flush()
        #expect(board.read("home/t1.md") == text("t1", title: "Mine", status: "Next"))
        #expect(board.read("home/t2.md") == text("t2", status: "Next"))
        #expect(model.tasks[key]?.title == "Mine")
        #expect(model.tasks[key]?.status == "Next")
        #expect(model.conflicts.isEmpty)
        #expect(!model.hasUnsavedEdits)
    }

    @Test("T09-04 A Task that the person moves to the Status just before the rename has the new name")
    func renameAfterAnUnsavedMove() async throws {
        let model = try await makeModel(board)
        model.setStatus("In Progress", for: key)
        try await model.renameStatus("In Progress", to: "Doing", in: "home")
        await model.flush()
        #expect(board.read("home/t1.md").contains("status: Doing\n"))
        #expect(cards(model) == ["To Do": ["t2", "t3"], "Doing": ["t1"], "Done": []])
        #expect(model.conflicts.isEmpty)
    }

    @Test("T09-28 A change of an Agent in the Project file stays when the person changes a different field")
    func editProjectKeepsTheChangeOfAnAgent() async throws {
        let model = try await makeModel(board)
        board.write("home/project.md", """
        ---
        name: Name of the Agent
        owner: codex
        statuses:
          - To Do | pink
          - Review | teal
          - Done | green | closed
        ---

        """)
        try await model.editProject("home") { $0.icon = "server" }

        let project = try await onDisk()
        #expect(project.name == "Name of the Agent")
        #expect(project.icon == "server")
        #expect(project.statuses.map(\.name) == ["To Do", "Review", "Done"])
        #expect(project.statuses.map(\.color) == [.pink, .teal, .green])
        #expect(board.read("home/project.md").contains("owner: codex\n"))
        #expect(model.projects == [project])
    }

    @Test("T09-28 The person and an Agent can both add a Status")
    func editProjectKeepsTheStatusOfAnAgent() async throws {
        let model = try await makeModel(board)
        board.write("home/project.md", "---\nname: Home\nstatuses:\n  - To Do | blue\n  - Review | teal\n  - Done | green | closed\n---\n")
        try await model.editProject("home") { try $0.addStatus("Blocked") }
        #expect(try await onDisk().statuses.map(\.name) == ["To Do", "Review", "Blocked", "Done"])
        #expect(names(model) == ["To Do", "Review", "Blocked", "Done"])
    }

    @Test("T09-30 An error in a Project change leaves the file and the board as they were")
    func errorInTheChange() async throws {
        let model = try await makeModel(board)
        let (projects, tasks, before) = (model.projects, model.tasks, board.items())
        await #expect(throws: StatusError.lastClosed) {
            try await model.editProject("home") {
                $0.name = "House"
                try $0.addStatus("Blocked")
                try $0.setClosed(false, for: "Done")
            }
        }
        #expect(board.items() == before)
        #expect(model.projects == projects)
        #expect(model.tasks == tasks)
    }

    @Test("T09-31 A refused rename, remove or Project name leaves the files and the board as they were")
    func refusedChange() async throws {
        let model = try await makeModel(board)
        let (projects, tasks, before) = (model.projects, model.tasks, board.items())
        await #expect(throws: StatusError.duplicateName) {
            try await model.renameStatus("To Do", to: "done", in: "home")
        }
        await #expect(throws: StatusError.lastClosed) {
            try await model.removeStatus("Done", movingTasksTo: "To Do", in: "home")
        }
        await #expect(throws: (any Error).self) { try await model.editProject("home") { $0.name = " " } }
        await #expect(throws: (any Error).self) { try await model.editProject("gone") { $0.name = "Gone" } }
        #expect(board.items() == before)
        #expect(model.projects == projects)
        #expect(model.tasks == tasks)
    }

    @Test("T09-32 The board shows each change at once, and the page, the open Task and the filter stay")
    func boardShowsEachChange() async throws {
        let model = try await makeModel(board)
        model.openTask = key
        model.filter.search = "Task"

        try await model.editProject("home") {
            $0.name = "House"
            try $0.addStatus("Blocked")
            $0.moveStatus(from: 0, to: 1)
        }
        #expect(model.projects.map(\.name) == ["House"])
        #expect(names(model) == ["In Progress", "To Do", "Blocked", "Done"])

        try await model.renameStatus("To Do", to: "Next", in: "home")
        #expect(names(model) == ["In Progress", "Next", "Blocked", "Done"])
        #expect(cards(model)["Next"] == ["t1", "t2", "t3"])

        try await model.removeStatus("Next", movingTasksTo: "Blocked", in: "home")
        #expect(names(model) == ["In Progress", "Blocked", "Done"])
        #expect(cards(model)["Blocked"] == ["t1", "t2", "t3"])

        #expect(model.page == .project("home"))
        #expect(model.openTask == key)
        #expect(model.filter.search == "Task")
    }

    @Test("T09-33 A remove keeps an unsaved edit, and a Task that just left the Status does not move")
    func removeKeepsUnsavedEdits() async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.title = "Mine" }
        model.setStatus("Done", for: TaskKey(project: "home", id: "t2"))
        try await model.removeStatus("To Do", movingTasksTo: "In Progress", in: "home")
        await model.flush()
        #expect(board.read("home/t1.md") == text("t1", title: "Mine", status: "In Progress"))
        #expect(cards(model) == ["In Progress": ["t1", "t3"], "Done": ["t2"]])
        #expect(model.conflicts.isEmpty)
        #expect(!model.hasUnsavedEdits)
    }

    @Test("T09-34 A remove also moves the Tasks that a filter hides")
    func removeMovesHiddenTasks() async throws {
        let model = try await makeModel(board)
        model.filter.search = "Task t1"
        try #require(cards(model)["To Do"] == ["t1"])
        try await model.removeStatus("To Do", movingTasksTo: "Done", in: "home")
        model.filter.search = ""
        #expect(cards(model) == ["In Progress": [], "Done": ["t1", "t2", "t3"]])
    }

    @Test("T09-35 A conflict in a different field does not stop a rename or a remove, and both versions stay",
          arguments: statusChanges)
    fileprivate func conflictBeforeTheChange(_ change: StatusChange) async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.title = "Mine" }
        board.write("home/t1.md", text("t1", title: "Theirs", status: "To Do"))
        try await change.run(model)

        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [.title])
        #expect(conflict.mine.title == "Mine")
        #expect(board.read("home/t1.md") == text("t1", title: "Theirs", status: change.status))
        #expect(model.tasks[key]?.title == "Theirs")
        #expect(model.tasks[key]?.status == change.status)
        #expect(names(model) == change.statuses)
    }

    @Test("T09-36 Text that the person types during a rename or a remove shows with the new Status at once, and is saved",
          arguments: statusChanges)
    fileprivate func typingDuringTheChange(_ change: StatusChange) async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        var work: Task<Void, any Error>?
        try await held.whileBusy {
            work = Task { try await change.run(model) }
            for _ in 0..<50 { await Task.yield() }
            model.edit(key) { $0.title = "Mine" }
        }
        try await #require(work).value
        #expect(model.tasks[key]?.title == "Mine")
        #expect(model.tasks[key]?.status == change.status)
        #expect(!model.hasUnknownStatus(key))
        #expect(cards(model)[change.status]?.filter { $0.hasPrefix("t") && $0.count == 2 } == ["t1", "t2", "t3"])
        await model.flush()
        #expect(board.read("home/t1.md") == text("t1", title: "Mine", status: change.status))
        #expect(model.tasks[key]?.status == change.status)
        #expect(model.conflicts.isEmpty)
    }

    @Test("T09-37 A rename or a remove that stops at a read-only Task is an error, and the same change finishes",
          arguments: statusChanges)
    fileprivate func changeAfterAStop(_ change: StatusChange) async throws {
        let model = try await makeModel(board)
        board.setPermissions(0o444, of: "home/t2.md")
        await #expect(throws: (any Error).self) { try await change.run(model) }
        #expect(names(model) == ["To Do", "In Progress", "Done"])

        board.setPermissions(0o644, of: "home/t2.md")
        try await change.run(model)
        #expect(names(model) == change.statuses)
        #expect(cards(model)[change.status] == ["t1", "t2", "t3"])
    }

    @Test("T09-36 A Task that the person moves to the Status during its rename or remove has the new Status at once",
          arguments: statusChanges)
    fileprivate func moveDuringTheChange(_ change: StatusChange) async throws {
        let moved = TaskKey(project: "home", id: "t2")
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        model.setStatus("In Progress", for: moved)
        await model.flush()
        var work: Task<Void, any Error>?
        try await held.whileBusy {
            work = Task { try await change.run(model) }
            for _ in 0..<50 { await Task.yield() }
            model.setStatus("To Do", for: moved)
        }
        try await #require(work).value
        #expect(model.tasks[moved]?.status == change.status)
        #expect(!model.hasUnknownStatus(moved))
        await model.flush()
        #expect(board.read("home/t2.md").contains("status: \(change.status)\n"))
        #expect(model.tasks[moved]?.status == change.status)
        #expect(model.conflicts.isEmpty)
    }

    @Test("T09-38 The number of Tasks in a Status is the number that a remove moves")
    func taskCountIsTheNumberThatMoves() async throws {
        board.write("home/n4.md", "---\ntitle: No status\n---\n")
        board.write("home/n5.md", text("n5", status: "Waiting"))
        board.write("home/n6.md", text("n6", status: "to do"))
        board.write("home/n7.md", text("n7", status: "Done"))
        board.write("work/project.md", "---\nname: Work\n---\n")
        board.write("work/w1.md", text("w1", status: "To Do"))
        board.write("home/project.md", "---\nname: Home\n---\n")
        for id in ["t1", "t2", "t3"] { board.write("home/\(id).md", text(id, status: "To Do")) }
        let model = BoardModel(disk: BoardDisk(root: board.root), saveDelay: .seconds(60))
        await model.start()
        try #require(model.problems.isEmpty)

        #expect(model.taskCount(of: "To Do", in: "home") == 4)
        #expect(model.taskCount(of: "In Progress", in: "home") == 0)
        #expect(model.taskCount(of: "Done", in: "home") == 1)
        #expect(model.taskCount(of: "To Do", in: "work") == 1)

        let count = model.taskCount(of: "To Do", in: "home")
        try await model.removeStatus("To Do", movingTasksTo: "In Progress", in: "home")
        #expect(model.taskCount(of: "In Progress", in: "home") == count)
        #expect(model.tasks[TaskKey(project: "home", id: "n5")]?.status == "Waiting")
        #expect(model.tasks[TaskKey(project: "home", id: "n6")]?.status == "to do")
    }

    @Test("T09-38 The number of Tasks in a Status has the Tasks that a filter hides, and follows an unsaved move")
    func taskCountWithAFilterAndAnUnsavedMove() async throws {
        let model = try await makeModel(board)
        model.filter.search = "Task t1"
        #expect(model.taskCount(of: "To Do", in: "home") == 3)
        model.setStatus("Done", for: key)
        #expect(model.taskCount(of: "To Do", in: "home") == 2)
        #expect(model.taskCount(of: "Done", in: "home") == 1)
    }

    @Test("T09-38 A Status or a Project that does not exist has no Tasks")
    func taskCountOfNothing() async throws {
        let model = try await makeModel(board)
        #expect(model.taskCount(of: "Gone", in: "home") == 0)
        #expect(model.taskCount(of: "To Do", in: "gone") == 0)
    }

    @Test("T09-43 A Status that an Agent gives a Task stays, and the number for the question is correct")
    func agentAddsATaskToAnEmptyStatus() async throws {
        let model = try await makeModel(board)
        board.write("home/t4.md", text("t4", status: "In Progress"))
        board.write("home/t5.md", text("t5", status: "In Progress"))
        try #require(model.taskCount(of: "In Progress", in: "home") == 0)
        let before = board.items()
        #expect(try await !model.removeStatusIfEmpty("In Progress", in: "home"))
        #expect(model.taskCount(of: "In Progress", in: "home") == 2)
        #expect(names(model) == ["To Do", "In Progress", "Done"])
        #expect(board.items() == before)
    }

    @Test("T09-43 An empty Status goes away on the board, and an error leaves the board as it was")
    func removeAnEmptyStatus() async throws {
        let model = try await makeModel(board)
        #expect(try await model.removeStatusIfEmpty("In Progress", in: "home"))
        #expect(names(model) == ["To Do", "Done"])
        #expect(try await onDisk().statuses.map(\.name) == ["To Do", "Done"])
        await #expect(throws: StatusError.lastClosed) { try await model.removeStatusIfEmpty("Done", in: "home") }
        #expect(names(model) == ["To Do", "Done"])
    }

    @Test("T09-43 An unsaved move into the Status keeps it, and an unsaved move out of it makes it empty")
    func unsavedMoveBeforeTheRemove() async throws {
        let model = try await makeModel(board)
        model.setStatus("In Progress", for: key)
        #expect(try await !model.removeStatusIfEmpty("In Progress", in: "home"))
        #expect(model.taskCount(of: "In Progress", in: "home") == 1)
        #expect(!model.hasUnsavedEdits)

        model.setStatus("Done", for: key)
        #expect(try await model.removeStatusIfEmpty("In Progress", in: "home"))
        #expect(cards(model) == ["To Do": ["t2", "t3"], "Done": ["t1"]])
        #expect(board.read("home/t1.md").contains("status: Done\n"))
    }
}
