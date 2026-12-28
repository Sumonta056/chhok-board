@testable import ChhokBoardKit
import Foundation
import Testing

@MainActor @Suite struct TaskNumberTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "ChhokBoardTests-\(UUID().uuidString)")

    private func write(_ text: String, to path: String) throws {
        let file = root.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private func read(_ path: String) throws -> String {
        try String(contentsOf: root.appending(path: path), encoding: .utf8)
    }

    private func start(numbers: Bool = true) async -> BoardModel {
        let model = BoardModel(disk: BoardDisk(root: root), saveDelay: .seconds(60), changes: { _ in AsyncStream { _ in } })
        model.numbersTasks = numbers
        await model.start()
        return model
    }

    private func number(_ id: String, in project: String = "home", of model: BoardModel) -> Int? {
        model.tasks[TaskKey(project: project, id: id)]?.number
    }

    @Test("Each Project counts from 1, in the order of the files, and only the header line is new") func numbersEachProject() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        for project in ["home", "work"] { try write("---\nname: \(project)\n---\n", to: "\(project)/project.md") }
        let text = "---\ntitle: B # note\nown: x\n---\n\nText  \n"
        try write(text, to: "home/b1.md")
        try await Task.sleep(for: .milliseconds(20))
        try write("---\ntitle: A\n---\n", to: "home/a1.md")
        try write("---\ntitle: C\n---\n", to: "work/c1.md")
        let model = await start()
        #expect(number("b1", of: model) == 1)
        #expect(number("a1", of: model) == 2)
        #expect(number("c1", in: "work", of: model) == 1)
        #expect(try read("home/b1.md").split(separator: "\n").filter { $0 != "number: 1" } == text.split(separator: "\n"))
        let before = try read("home/a1.md")
        await model.reload()
        #expect(try read("home/a1.md") == before)
    }

    @Test("A new Task gets the next number, and a deleted number does not come back") func nextNumber() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write("---\nname: Home\n---\n", to: "home/project.md")
        try write("---\ntitle: A\nnumber: 4\n---\n", to: "home/a1.md")
        let model = await start()
        try FileManager.default.removeItem(at: root.appending(path: "home/a1.md"))
        await model.reload()
        await model.addTask(titled: "New", status: "To Do", in: "home")
        let task = try #require(model.tasks.values.first { $0.title == "New" })
        #expect(task.number == 5)
        #expect(task.name == "Task : 05")
        #expect(try read("home/\(task.id).md").contains("\nnumber: 5\n"))
    }

    @Test("A copy gets a new number, and the first Task keeps its number") func copy() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write("---\nname: Home\n---\n", to: "home/project.md")
        try write("---\ntitle: A\nnumber: 1\n---\n", to: "home/z9.md")
        let model = await start()
        try write("---\ntitle: A\nnumber: 1\n---\n", to: "home/a1.md")
        await model.reload()
        #expect(number("z9", of: model) == 1)
        #expect(number("a1", of: model) == 2)
    }

    @Test("An open edit keeps the number, and the save keeps both") func openEdit() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write("---\nname: Home\n---\n", to: "home/project.md")
        try write("---\ntitle: A\n---\n", to: "home/a1.md")
        let model = await start(numbers: false)
        let key = TaskKey(project: "home", id: "a1")
        model.setDescription("Mine\n", for: key)
        model.numbersTasks = true
        await model.reload()
        #expect(model.tasks[key]?.number == 1)
        await model.flush()
        #expect(model.tasks[key]?.number == 1)
        #expect(model.tasks[key]?.description == "Mine\n")
        #expect(model.conflicts.isEmpty)
        let text = try read("home/a1.md")
        #expect(text.contains("number: 1\n") && text.contains("Mine"))
    }

    @Test("A wrong number does not hide the Task", arguments: ["x", "0", "-3", "1.5", "[1]", "99999999999999999999"])
    func wrongNumber(_ value: String) async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write("---\nname: Home\n---\n", to: "home/project.md")
        try write("---\ntitle: A\nnumber: \(value)\n---\n", to: "home/a1.md")
        let model = await start()
        #expect(model.problems.isEmpty)
        #expect(number("a1", of: model) == 1)
    }

    @Test("The search finds a Task by its number") func search() {
        var task = BoardTask(id: "a1", title: "Title", status: "To Do")
        task.number = 7
        #expect(BoardFilter(search: "07").matches(task))
        #expect(!BoardFilter(search: "08").matches(task))
    }
}
