@testable import ChhokBoardKit
import Foundation
import Testing

@Sendable func silentWatch(_ root: URL) -> AsyncStream<Void> {
    AsyncStream { _ in }
}

@MainActor
func makeModel(
    _ board: TemporaryBoard, disk: BoardDisk? = nil, saveDelay: Duration = .seconds(60),
    changes: @escaping @Sendable (URL) -> AsyncStream<Void> = silentWatch
) async throws -> BoardModel {
    board.write("home/project.md", "---\nname: Home\n---\n")
    for (id, order) in [("t1", 1000), ("t2", 2000), ("t3", 3000)] {
        board.write("home/\(id).md", "---\ntitle: Task \(id)\nstatus: To Do\norder: \(order)\n---\n")
    }
    let model = BoardModel(disk: disk ?? BoardDisk(root: board.root), saveDelay: saveDelay, changes: changes)
    await model.start()
    try #require(model.loadError == nil)
    try #require(model.problems.isEmpty)
    try #require(model.tasks.count == 3)
    return model
}

@MainActor
@Suite(.mainActorLimit) struct BoardModelTests {
    private let board = TemporaryBoard()

    private func started(at path: String = "") async -> BoardModel {
        let root = path.isEmpty ? board.root : board.root.appending(path: path)
        let model = BoardModel(disk: BoardDisk(root: root))
        await model.start()
        return model
    }

    private func project(_ id: String, name: String, statuses: [String] = []) {
        let list = statuses.isEmpty ? "" : "statuses:\n" + statuses.map { "  - \($0)\n" }.joined()
        board.write("\(id)/project.md", "---\nname: \(name)\n\(list)---\n")
    }

    private func task(_ path: String, status: String, order: Int? = nil) {
        let line = order.map { "order: \($0)\n" } ?? ""
        board.write("\(path).md", "---\ntitle: A\nstatus: \(status)\n\(line)---\n")
    }

    private func key(_ id: String, in project: String = "home") -> TaskKey {
        TaskKey(project: project, id: id)
    }

    private func cards(_ model: BoardModel, in project: String = "home") -> [[String]] {
        model.columns(of: project).map { $0.tasks.map(\.id) }
    }

    @Test("A started model shows the Tasks in the columns of the Project")
    func startedModelShowsTheTasks() async throws {
        let model = try await makeModel(board)
        #expect(model.projects.map(\.id) == ["home"])
        #expect(model.page == .project("home"))
        #expect(model.openTask == nil)
        #expect(model.columns(of: "home").map(\.status.name) == ["To Do", "In Progress", "Done"])
        #expect(cards(model) == [["t1", "t2", "t3"], [], []])
    }

    @Test("Start selects the first Project in the order of the sidebar")
    func startSelectsTheFirstProject() async {
        project("a", name: "Work")
        project("z", name: "Home")
        let model = await started()
        #expect(model.projects.map(\.id) == ["z", "a"])
        #expect(model.page == .project("z"))
    }

    @Test("Start without a Project selects all Projects and is no error")
    func startWithoutAProject() async {
        let model = await started()
        #expect(model.page == .all)
        #expect(model.loadError == nil)
        #expect(model.projects.isEmpty)
        #expect(model.openCount(of: nil) == 0)
    }

    @Test("T01-28 A Central Folder that is a file sets the error, and a later reload clears it")
    func centralFolderIsAFile() async throws {
        board.write("board", "x")
        let model = await started(at: "board")
        #expect(try #require(model.loadError).contains("not a folder"))
        #expect(model.projects.isEmpty)
        #expect(model.page == .all)

        try FileManager.default.removeItem(at: board.root.appending(path: "board"))
        project("board/home", name: "Home")
        await model.reload()
        #expect(model.loadError == nil)
        #expect(model.projects.map(\.name) == ["Home"])
    }

    @Test("T01-28 A Central Folder that loses its read permission sets the error, and the page stays for a later reload")
    func centralFolderLosesItsPermission() async throws {
        project("board/home", name: "Home")
        project("board/work", name: "Work")
        task("board/work/a1", status: "To Do")
        let model = await started(at: "board")
        model.page = .project("work")

        board.setPermissions(0o000, of: "board")
        defer { board.setPermissions(0o755, of: "board") }
        await model.reload()
        #expect(try #require(model.loadError).isEmpty == false)

        board.setPermissions(0o755, of: "board")
        await model.reload()
        #expect(model.loadError == nil)
        #expect(model.page == .project("work"))
        #expect(cards(model, in: "work") == [["a1"], [], []])
    }

    @Test("T01-29 The problem of a broken Task reaches the model, and a reload of the corrected file clears it")
    func problemsReachTheModel() async throws {
        let model = try await makeModel(board)
        board.write("home/t2.md", "---\ntitle: Bad\ndue: tomorrow\n---\n")
        await model.reload()
        #expect(model.problems == [
            FileProblem(path: "home/t2.md", message: "The value of due is not correct: tomorrow"),
        ])
        #expect(model.loadError == nil)
        #expect(cards(model) == [["t1", "t3"], [], []])

        task("home/t2", status: "To Do", order: 2000)
        await model.reload()
        #expect(model.problems.isEmpty)
        #expect(cards(model) == [["t1", "t2", "t3"], [], []])
    }

    @Test("T01-34 Each column is sorted by order, then by ID, and Tasks without an order are last")
    func columnsAreSorted() async {
        project("home", name: "Home")
        task("home/a1", status: "To Do")
        task("home/d4", status: "To Do", order: 1000)
        task("home/b2", status: "To Do", order: 1000)
        task("home/c3", status: "To Do", order: 500)
        task("home/f6", status: "Done", order: 2)
        task("home/e5", status: "Done", order: 10)
        #expect(cards(await started()) == [["c3", "b2", "d4", "a1"], [], ["f6", "e5"]])
    }

    @Test("T01-38 A Task with an unknown Status is in the first column in its order, is marked, and its file stays")
    func unknownStatusIsInTheFirstColumn() async {
        project("home", name: "Home")
        task("home/a1", status: "To Do", order: 1000)
        task("home/b2", status: "Blocked", order: 1500)
        task("home/c3", status: "To Do", order: 2000)
        task("home/d4", status: "Done")
        let before = board.items().filter { $0.key.hasPrefix("home") }
        let model = await started()
        #expect(cards(model) == [["a1", "b2", "c3"], [], ["d4"]])
        #expect(model.hasUnknownStatus(key("b2")))
        #expect(["a1", "c3", "d4"].allSatisfy { !model.hasUnknownStatus(key($0)) })
        #expect(model.tasks[key("b2")]?.status == "Blocked")
        #expect(model.openCount(of: "home") == 3)
        await model.reload()
        #expect(board.items().filter { $0.key.hasPrefix("home") } == before)
        #expect(board.names(in: "") == guideFiles + ["home"])
    }

    @Test("T01-38 A Status of another Project is unknown")
    func statusOfAnotherProjectIsUnknown() async {
        project("home", name: "Home")
        project("work", name: "Work", statuses: ["Next | blue", "Review | teal", "Shipped | green | closed"])
        task("home/a1", status: "Review")
        task("work/a1", status: "Review")
        let model = await started()
        #expect(model.hasUnknownStatus(key("a1")))
        #expect(!model.hasUnknownStatus(key("a1", in: "work")))
        #expect(cards(model) == [["a1"], [], []])
        #expect(cards(model, in: "work") == [[], ["a1"], []])
    }

    @Test("T01-38 A Task with an unknown Status counts like the first column where it shows")
    func unknownStatusCountsLikeItsColumn() async {
        project("home", name: "Home", statuses: ["Done | green | closed", "To Do | blue"])
        task("home/a1", status: "Blocked")
        task("home/b2", status: "To Do")
        let model = await started()
        #expect(cards(model) == [["a1"], ["b2"]])
        #expect(model.openCount(of: "home") == 1)
        #expect(model.openCount(of: nil) == 1)
    }

    @Test("The open count has no closed Task, and without a Project it counts all Projects")
    func openCountHasNoClosedTask() async {
        project("home", name: "Home")
        project("work", name: "Work", statuses: ["Next | blue", "Shipped | green | closed", "Dropped | pink | closed"])
        project("zoo", name: "Zoo")
        task("home/a1", status: "To Do")
        task("home/b2", status: "In Progress")
        task("home/c3", status: "Done")
        task("work/a1", status: "Next")
        task("work/b2", status: "Shipped")
        task("work/c3", status: "Dropped")
        let model = await started()
        #expect(model.openCount(of: "home") == 2)
        #expect(model.openCount(of: "work") == 1)
        #expect(model.openCount(of: "zoo") == 0)
        #expect(model.openCount(of: nil) == 3)
    }

    @Test("Reload keeps the page and shows the new files")
    func reloadKeepsThePage() async {
        project("home", name: "Home")
        project("work", name: "Work")
        task("work/a1", status: "To Do")
        let model = await started()
        model.page = .project("work")
        project("apple", name: "Apple")
        task("work/a1", status: "Done")
        task("work/b2", status: "To Do")
        board.write("work/attachments/b2/x.png", "x")
        await model.reload()
        #expect(model.projects.map(\.id) == ["apple", "home", "work"])
        #expect(model.page == .project("work"))
        #expect(cards(model, in: "work") == [["b2"], [], ["a1"]])
        #expect(model.attachments[key("b2", in: "work")]?.map(\.name) == ["x.png"])

        model.page = .all
        await model.reload()
        #expect(model.page == .all)
    }

    @Test("Reload selects the first Project when the Project of the page is gone, and all Projects when none is left")
    func reloadLeavesAMissingProject() async throws {
        project("home", name: "Home")
        project("work", name: "Work")
        task("work/a1", status: "To Do")
        let model = await started()
        model.page = .project("work")
        try FileManager.default.removeItem(at: board.root.appending(path: "work"))
        await model.reload()
        #expect(model.page == .project("home"))
        #expect(model.openCount(of: nil) == 0)
        try FileManager.default.removeItem(at: board.root.appending(path: "home"))
        await model.reload()
        #expect(model.page == .all)
    }

    @Test("A Project or Task that does not exist has no columns, no count and no mark")
    func missingProjectAndTask() async throws {
        let model = try await makeModel(board)
        #expect(model.columns(of: "gone").isEmpty)
        #expect(model.openCount(of: "gone") == 0)
        #expect(!model.hasUnknownStatus(key("t1", in: "gone")))
        #expect(!model.hasUnknownStatus(key("gone")))
    }

    private func startedWithABrokenFolder() async throws -> BoardModel {
        board.write("board", "x")
        let model = await started(at: "board")
        try #require(model.loadError != nil)
        try #require(model.page == .all)
        return model
    }

    private func repairFolder() throws {
        try FileManager.default.removeItem(at: board.root.appending(path: "board"))
        project("board/alpha", name: "Alpha")
        task("board/alpha/a1", status: "To Do")
    }

    @Test("T04-70 After a failed start, a second start keeps the new Project and its open Task")
    func secondStartKeepsANewProject() async throws {
        let model = try await startedWithABrokenFolder()
        try repairFolder()
        await model.addProject(named: "Zeta", icon: "home", repository: nil)
        await model.addTask(titled: "One", status: "To Do", in: "zeta")
        try #require(model.loadError == nil)
        try #require(model.page == .project("zeta"))
        let open = try #require(model.openTask)
        try #require(open.project == "zeta")

        for _ in 1...2 {
            await model.start()
            #expect(model.projects.map(\.id) == ["alpha", "zeta"])
            #expect(model.page == .project("zeta"))
            #expect(model.openTask == open)
        }
    }

    @Test("T04-70 After a failed start and a good reload, a second start keeps the page that the person opens")
    func secondStartKeepsASelectedPage() async throws {
        let model = try await startedWithABrokenFolder()
        try repairFolder()
        project("board/zeta", name: "Zeta")
        task("board/zeta/z1", status: "To Do")
        await model.reload()
        model.page = .project("zeta")
        model.openTask = key("z1", in: "zeta")

        await model.start()
        #expect(model.page == .project("zeta"))
        #expect(model.openTask == key("z1", in: "zeta"))
    }

    @Test("T04-70 A later start opens the first Project when the person opened no page after a failed start",
          arguments: [false, true])
    func laterStartOpensTheFirstProject(_ failsToAdd: Bool) async throws {
        let model = try await startedWithABrokenFolder()
        await model.start()
        try #require(model.loadError != nil)
        if failsToAdd {
            await model.addProject(named: "Zeta", icon: "home", repository: nil)
            try #require(model.actionError != nil)
        }
        try repairFolder()

        await model.start()
        #expect(model.loadError == nil)
        #expect(model.page == .project("alpha"))
        #expect(cards(model, in: "alpha") == [["a1"], [], []])
    }

    @Test("T04-71 A second start shows the changes of an Agent and keeps the open Task")
    func secondStartReadsTheFiles() async throws {
        let model = try await makeModel(board)
        model.openTask = key("t1")
        task("home/t1", status: "Done", order: 1000)
        task("home/t4", status: "To Do", order: 4000)
        try FileManager.default.removeItem(at: board.root.appending(path: "home/t2.md"))
        project("work", name: "Work")

        await model.start()
        #expect(model.projects.map(\.id) == ["home", "work"])
        #expect(cards(model) == [["t3", "t4"], [], ["t1"]])
        #expect(model.tasks[key("t1")]?.title == "A")
        #expect(model.page == .project("home"))
        #expect(model.openTask == key("t1"))
    }

    @Test("T04-71 A second start opens the first Project when the folder of the open Project is gone")
    func secondStartLeavesAMissingProject() async throws {
        project("home", name: "Home")
        project("work", name: "Work")
        task("work/a1", status: "To Do")
        let model = await started()
        model.page = .project("work")
        model.openTask = key("a1", in: "work")
        try FileManager.default.removeItem(at: board.root.appending(path: "work"))

        await model.start()
        #expect(model.projects.map(\.id) == ["home"])
        #expect(model.page == .project("home"))
        #expect(model.openTask == nil)
    }
}
