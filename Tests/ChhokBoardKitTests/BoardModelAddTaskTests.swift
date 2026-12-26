@testable import ChhokBoardKit
import Foundation
import Testing

@MainActor
@Suite(.mainActorLimit) struct BoardModelAddTaskTests {
    private let board = TemporaryBoard()

    private func started(at path: String = "") async throws -> BoardModel {
        let root = path.isEmpty ? board.root : board.root.appending(path: path)
        let model = BoardModel(disk: BoardDisk(root: root))
        await model.start()
        try #require(model.loadError == nil)
        try #require(model.problems.isEmpty)
        return model
    }

    private func started(orders: [String?], status: String = "To Do") async throws -> BoardModel {
        board.write("home/project.md", "---\nname: Home\n---\n")
        for (index, order) in orders.enumerated() {
            let line = order.map { "order: \($0)\n" } ?? ""
            board.write("home/t\(index + 1).md", "---\ntitle: Old \(index + 1)\nstatus: \(status)\n\(line)---\n")
        }
        let model = try await started()
        try #require(model.tasks.count == orders.count)
        return model
    }

    private func titles(_ model: BoardModel) -> [[String]] {
        model.columns(of: "home").map { $0.tasks.map(\.title) }
    }

    private func files() -> [String: TemporaryBoard.Item] {
        board.items().filter { $0.value.type == .typeRegular }
    }

    private func isReadable(_ message: String) -> Bool {
        let codeTexts = ["ChhokBoardKit", "DiskError", "Domain=", "unknownProject", "be completed"]
        return !message.isEmpty && !codeTexts.contains { message.contains($0) }
    }

    private func expectTheSameAfterARestart(_ model: BoardModel) async throws {
        let restarted = try await started()
        #expect(restarted.tasks == model.tasks)
        #expect(titles(restarted) == titles(model))
    }

    @Test("T03-07 A new Task has a trimmed title, is before the first Task and is open")
    func exampleOfTheTicket() async throws {
        let model = try await makeModel(board)
        let before = files()
        await model.addTask(titled: "  Call mom ", status: "To Do", in: "home")
        #expect(model.actionError == nil)
        #expect(model.page == .project("home"))
        #expect(titles(model) == [["Call mom", "Task t1", "Task t2", "Task t3"], [], []])

        let key = try #require(model.openTask)
        #expect(key.project == "home")
        #expect(model.tasks[key]?.title == "Call mom")
        #expect(model.tasks[key]?.status == "To Do")
        #expect(model.columns(of: "home").first?.tasks.first?.id == key.id)

        let after = files()
        #expect(Set(after.keys).subtracting(before.keys) == ["home/\(key.id).md"])
        #expect(after.filter { before[$0.key] != nil } == before)
        try await expectTheSameAfterARestart(model)
    }

    @Test("T03-07 A new Task in an empty column is its first Task, and the other columns stay the same")
    func emptyColumn() async throws {
        let model = try await makeModel(board)
        let before = files()
        await model.addTask(titled: "Call mom", status: "In Progress", in: "home")
        #expect(model.actionError == nil)
        #expect(titles(model) == [["Task t1", "Task t2", "Task t3"], ["Call mom"], []])
        #expect(files().filter { before[$0.key] != nil } == before)
        try await expectTheSameAfterARestart(model)
    }

    @Test("T03-07 Each new Task is first and changes no other file, for all orders in the column", arguments: [
        [], [nil], [nil, nil, nil], ["1000", nil], ["0"], ["0.0001", "0.0002"], ["-0.0001"], ["5e-324"],
        ["-1000", "1000"], ["500", "500"], ["-1e17"], ["-1e20", "1000"], ["-1e20", nil], ["-1e300"],
        ["-1.7e308"], ["1e20"], ["1e300", nil],
    ] as [[String?]])
    func severalNewTasks(_ orders: [String?]) async throws {
        let model = try await started(orders: orders)
        var expected = orders.indices.map { "Old \($0 + 1)" }
        for number in 1...4 {
            let before = files()
            await model.addTask(titled: "New \(number)", status: "To Do", in: "home")
            try #require(model.actionError == nil)
            expected.insert("New \(number)", at: 0)
            #expect(titles(model) == [expected, [], []])
            #expect(model.openTask.flatMap { model.tasks[$0]?.title } == "New \(number)")
            let after = files()
            #expect(after.count == before.count + 1)
            #expect(after.filter { before[$0.key] != nil } == before)
        }
        try await expectTheSameAfterARestart(model)
    }

    @Test("T03-07 A new Task is before a Task with an unknown Status in the first column", arguments: [
        "Waiting", "to do",
    ])
    func unknownStatusInTheFirstColumn(_ status: String) async throws {
        _ = try await makeModel(board)
        let unknown = "---\ntitle: Unknown\nstatus: \(status)\norder: -5000\n---\n"
        board.write("home/u1.md", unknown)
        let model = try await started()
        try #require(titles(model)[0] == ["Unknown", "Task t1", "Task t2", "Task t3"])

        await model.addTask(titled: "Call mom", status: "To Do", in: "home")
        #expect(model.actionError == nil)
        #expect(titles(model) == [["Call mom", "Unknown", "Task t1", "Task t2", "Task t3"], [], []])
        #expect(board.read("home/u1.md") == unknown)
        try await expectTheSameAfterARestart(model)
    }

    @Test("T03-07 A new Task goes only to its Project when another Project has a Task with the same ID")
    func anotherProject() async throws {
        board.write("work/project.md", "---\nname: Work\n---\n")
        board.write("work/t1.md", "---\ntitle: Work t1\nstatus: To Do\norder: -8000\n---\n")
        board.write("home/project.md", "---\nname: Home\n---\n")
        board.write("home/t1.md", "---\ntitle: Task t1\nstatus: To Do\norder: 1000\n---\n")
        let model = try await started()
        await model.addTask(titled: "Call mom", status: "To Do", in: "work")
        #expect(model.actionError == nil)
        #expect(model.openTask?.project == "work")
        #expect(model.columns(of: "work")[0].tasks.map(\.title) == ["Call mom", "Work t1"])
        #expect(titles(model) == [["Task t1"], [], []])
        #expect(board.names(in: "home") == ["project.md", "t1.md"])
        try await expectTheSameAfterARestart(model)
    }

    @Test("T03-03 A title with only spaces adds no Task and is not an error", arguments: [
        "", "   ", " \t\n", "\u{85}\u{2028} \u{2029}",
    ])
    func titleWithOnlySpaces(_ title: String) async throws {
        let model = try await makeModel(board)
        let open = TaskKey(project: "home", id: "t2")
        model.openTask = open
        let tasks = model.tasks
        let before = board.items()
        await model.addTask(titled: title, status: "To Do", in: "home")
        #expect(model.actionError == nil)
        #expect(model.tasks == tasks)
        #expect(model.openTask == open)
        #expect(model.page == .project("home"))
        #expect(board.items() == before)
    }

    @Test("T03-06 Two Tasks that are added at the same moment both show and have two files")
    func addedAtTheSameMoment() async throws {
        let model = try await makeModel(board)
        async let first: Void = model.addTask(titled: "First", status: "To Do", in: "home")
        async let second: Void = model.addTask(titled: "Second", status: "To Do", in: "home")
        _ = await (first, second)
        #expect(model.actionError == nil)
        #expect(model.tasks.count == 5)
        #expect(Set(titles(model)[0].prefix(2)) == ["First", "Second"])
        #expect(titles(model)[0].suffix(3) == ["Task t1", "Task t2", "Task t3"])
        #expect(["First", "Second"].contains(model.openTask.flatMap { model.tasks[$0]?.title }))
        #expect(board.names(in: "home").count == 6)
        try await expectTheSameAfterARestart(model)
    }

    @Test("T03-08 A new Task in a closed Status is first in that column and is not an open Task")
    func closedStatus() async throws {
        let model = try await started(orders: ["1000", "2000"], status: "Done")
        #expect(model.openCount(of: "home") == 0)
        await model.addTask(titled: "Already done", status: "Done", in: "home")
        #expect(model.actionError == nil)
        #expect(titles(model) == [[], [], ["Already done", "Old 1", "Old 2"]])
        #expect(model.openCount(of: "home") == 0)
        #expect(model.openTask.flatMap { model.tasks[$0]?.status } == "Done")
        try await expectTheSameAfterARestart(model)
    }

    @Test("T03-09 A deleted Project folder gives an error and adds no Task, and the next Task clears the error")
    func deletedProjectFolder() async throws {
        _ = try await makeModel(board)
        board.write("work/project.md", "---\nname: Work\n---\n")
        let model = BoardModel(disk: BoardDisk(root: board.root), saveDelay: .seconds(60), changes: silentWatch)
        await model.start()
        try #require(model.loadError == nil)
        try #require(model.problems.isEmpty)
        let open = TaskKey(project: "home", id: "t2")
        model.page = .project("work")
        model.openTask = open
        let tasks = model.tasks
        try FileManager.default.removeItem(at: board.root.appending(path: "home"))

        await model.addTask(titled: "Lost", status: "To Do", in: "home")
        #expect(isReadable(try #require(model.actionError)))
        #expect(model.tasks == tasks)
        #expect(model.openTask == open)
        #expect(model.page == .project("work"))
        #expect(board.names(in: "") == guideFiles + ["work"])

        await model.addTask(titled: "Works", status: "To Do", in: "work")
        #expect(model.actionError == nil)
        #expect(model.columns(of: "work")[0].tasks.map(\.title) == ["Works"])
        #expect(model.openTask?.project == "work")
    }

    @Test("T03-09 A deleted Project that the model does not show after a reload gives an error")
    func deletedProjectAfterAReload() async throws {
        let model = try await makeModel(board)
        try FileManager.default.removeItem(at: board.root.appending(path: "home"))
        await model.reload()
        try #require(model.projects.isEmpty)
        await model.addTask(titled: "Lost", status: "To Do", in: "home")
        #expect(isReadable(try #require(model.actionError)))
        #expect(model.tasks.isEmpty)
        #expect(model.openTask == nil)
        #expect(model.page == .all)
        #expect(board.names(in: "") == guideFiles)
    }

    @Test("T03-10 A Project folder without write permission gives an error, and the same title works after that",
          arguments: [0o500, 0o000])
    func folderWithoutWritePermission(_ permissions: Int) async throws {
        let model = try await makeModel(board)
        let open = TaskKey(project: "home", id: "t2")
        model.page = .all
        model.openTask = open
        let tasks = model.tasks
        let names = board.names(in: "home")
        board.setPermissions(permissions, of: "home")
        defer { board.setPermissions(0o755, of: "home") }

        await model.addTask(titled: "Keep me", status: "To Do", in: "home")
        #expect(isReadable(try #require(model.actionError)))
        #expect(model.tasks == tasks)
        #expect(model.openTask == open)
        #expect(model.page == .all)

        board.setPermissions(0o755, of: "home")
        #expect(board.names(in: "home") == names)
        await model.addTask(titled: "Keep me", status: "To Do", in: "home")
        #expect(model.actionError == nil)
        #expect(titles(model)[0] == ["Keep me", "Task t1", "Task t2", "Task t3"])
        #expect(model.openTask.flatMap { model.tasks[$0]?.title } == "Keep me")
        try await expectTheSameAfterARestart(model)
    }
}
