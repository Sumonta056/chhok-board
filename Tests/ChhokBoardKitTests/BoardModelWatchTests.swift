@testable import ChhokBoardKit
import Foundation
import Synchronization
import Testing

@MainActor
@Suite(.timeLimit(.minutes(2))) struct BoardModelWatchTests {
    private let board = TemporaryBoard()
    private let elsewhere = TemporaryBoard()
    private let key = TaskKey(project: "home", id: "t1")
    private let removedText = "The file of this task was removed"

    private func watchedModel(saveDelay: Duration = .seconds(60)) async throws -> BoardModel {
        let model = try await makeModel(board, saveDelay: saveDelay)
        try await Task.sleep(for: .seconds(1))
        return model
    }

    private func waits(until isDone: () -> Bool) async throws -> Bool {
        let end = ContinuousClock.now + .seconds(15)
        while ContinuousClock.now < end {
            if isDone() { return true }
            try await Task.sleep(for: .milliseconds(20))
        }
        return isDone()
    }

    private func writeTask(_ id: String, title: String, status: String = "To Do", more: String = "") {
        board.write("home/\(id).md", "---\ntitle: \(title)\nstatus: \(status)\n\(more)---\n")
    }

    private func remove(_ path: String) throws {
        try FileManager.default.removeItem(at: board.root.appending(path: path))
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    private func blockMainActor(for seconds: Double) {
        Thread.sleep(forTimeInterval: seconds)
    }

    @Test("T05-05 A removed Central Folder gives an error, and the board shows again when the folder comes back")
    func centralFolderComesBack() async throws {
        board.write("work/project.md", "---\nname: Work\n---\n")
        let model = try await watchedModel()
        model.page = .project("work")
        let away = elsewhere.root.appending(path: "away")

        try FileManager.default.moveItem(at: board.root, to: away)
        try #require(try await waits { model.loadError != nil }, "A removed folder gives no error")
        try #require(!exists(board.root), "The app made an empty folder in place of the removed one")

        try FileManager.default.moveItem(at: away, to: board.root)
        #expect(try await waits { model.loadError == nil })
        #expect(model.projects.map(\.id) == ["home", "work"])
        #expect(model.tasks.count == 3)
        #expect(model.page == .project("work"))
    }

    @Test("T05-06 A change that arrives during a reload shows after a second reload")
    func reloadsAgainAfterAChangeDuringAReload() async throws {
        let model = try await watchedModel()
        writeTask("t1", title: "First")
        let reload = Task { await model.reload() }
        await Task.yield()
        blockMainActor(for: 0.3)
        writeTask("t1", title: "Second")
        blockMainActor(for: 0.5)
        await reload.value
        #expect(try await waits { model.tasks[key]?.title == "Second" })
    }

    @Test("T05-06 A reload that is asked for during a reload ends with the newest files")
    func secondReloadHasTheNewestFiles() async throws {
        let model = try await watchedModel()
        writeTask("t1", title: "First")
        let reload = Task { await model.reload() }
        await Task.yield()
        blockMainActor(for: 0.3)
        writeTask("t1", title: "Second")
        await model.reload()
        #expect(model.tasks[key]?.title == "Second")
        await reload.value
        #expect(model.tasks[key]?.title == "Second")
    }

    @Test("T05-07 The problem of a half-written file goes away when the file is complete")
    func halfWrittenFile() async throws {
        let model = try await watchedModel()
        board.write("home/t1.md", "---\ntitle: Hal")
        #expect(try await waits { model.problems.map(\.path) == ["home/t1.md"] })
        writeTask("t1", title: "Half and half")
        #expect(try await waits { model.problems.isEmpty && model.tasks[key]?.title == "Half and half" })
    }

    @Test("T05-08 An unsaved edit and the change of an Agent to a different field are both correct after the save")
    func keepsAnUnsavedEdit() async throws {
        let model = try await watchedModel()
        model.setTitle("My title", for: key)
        writeTask("t1", title: "Task t1", more: "order: 1000\ntags: [agent]\n")
        writeTask("t2", title: "Agent was here")
        #expect(try await waits { model.tasks[TaskKey(project: "home", id: "t2")]?.title == "Agent was here" })
        #expect(model.tasks[key]?.title == "My title")

        await model.flush()
        #expect(model.tasks[key]?.title == "My title")
        #expect(model.tasks[key]?.tags == ["agent"])
        #expect(model.conflicts.isEmpty)
        let saved = try TaskFile.decode(board.read("home/t1.md"), id: "t1", defaultStatus: "To Do")
        #expect(saved.title == "My title")
        #expect(saved.tags == ["agent"])
    }

    @Test("T05-09 The open Task closes with a message when a reload does not find its file")
    func aDeletedOpenTaskCloses() async throws {
        let model = try await makeModel(board)
        model.openTask = key
        try remove("home/t1.md")
        await model.reload()
        #expect(model.openTask == nil)
        #expect(model.notice?.text == removedText)
    }

    @Test("T05-09 The open Task closes with a message without an action of the person")
    func aDeletedOpenTaskClosesByItself() async throws {
        let model = try await watchedModel()
        model.openTask = key
        try remove("home/t1.md")
        #expect(try await waits { model.openTask == nil })
        #expect(model.notice?.text == removedText)
        #expect(model.tasks[key] == nil)
    }

    @Test("T05-09 The open Task stays open without a message when the file of a different Task is removed")
    func aDifferentDeletedTaskClosesNothing() async throws {
        let model = try await watchedModel()
        model.openTask = key
        try remove("home/t2.md")
        #expect(try await waits { model.tasks.count == 2 })
        #expect(model.openTask == key)
        #expect(model.notice == nil)
    }

    @Test("T05-10 The open Task with an unsaved edit stays open when its file is removed, and the save writes the file")
    func aDeletedTaskWithAnEditStays() async throws {
        let model = try await watchedModel()
        model.openTask = key
        model.setTitle("My title", for: key)
        try remove("home/t1.md")
        try remove("home/t2.md")
        #expect(try await waits { model.tasks.count == 2 })
        #expect(model.openTask == key)
        #expect(model.notice == nil)
        #expect(model.tasks[key]?.title == "My title")

        await model.flush()
        #expect(board.read("home/t1.md").contains("My title"))
        await model.reload()
        #expect(model.openTask == key)
        #expect(model.notice == nil)
        #expect(model.tasks[key]?.title == "My title")
        #expect(!model.hasUnsavedEdits)
    }

    @Test("T05-11 A Status that an Agent renames changes the columns and marks the Tasks with the old name")
    func renamedStatus() async throws {
        let model = try await watchedModel()
        let files = board.items().filter { $0.key.hasPrefix("home/t") }
        board.write("home/project.md", "---\nname: Home\nstatuses:\n  - Ideas\n  - Next\n  - Done\n---\n")
        #expect(try await waits { model.columns(of: "home").map(\.status.name) == ["Ideas", "Next", "Done"] })
        #expect(model.columns(of: "home").map { $0.tasks.map(\.id) } == [["t1", "t2", "t3"], [], []])
        #expect(model.tasks.keys.allSatisfy { model.hasUnknownStatus($0) })
        #expect(board.items().filter { $0.key.hasPrefix("home/t") } == files)
    }

    @Test("T05-12 A Project folder that an Agent adds shows in the sidebar, and the page stays")
    func addedProject() async throws {
        let model = try await watchedModel()
        board.write("garden/project.md", "---\nname: Garden\n---\n")
        board.write("garden/g1.md", "---\ntitle: Water\nstatus: To Do\n---\n")
        #expect(try await waits { model.projects.map(\.name) == ["Garden", "Home"] && model.tasks.count == 4 })
        #expect(model.page == .project("home"))
        #expect(model.openCount(of: "garden") == 1)
    }

    @Test("T05-13 A Task with an unknown Status shows in the first column, and flush does not change its file")
    func unknownStatusShowsFirstAndStaysInTheFile() async throws {
        let model = try await makeModel(board)
        writeTask("t1", title: "Odd", status: "Waiting")
        let files = board.items()
        await model.reload()
        #expect(model.columns(of: "home")[0].tasks.contains { $0.id == "t1" })
        #expect(model.hasUnknownStatus(key))
        await model.flush()
        #expect(board.items() == files)
    }

    @Test("T05-25 The app's own save gives no conflict, no message and no new save")
    func ownSave() async throws {
        let model = try await watchedModel(saveDelay: .milliseconds(50))
        model.openTask = key
        model.setTitle("My title", for: key)
        #expect(try await waits { !model.hasUnsavedEdits })
        let saved = board.items()["home/t1.md"]
        try await Task.sleep(for: .seconds(1))
        writeTask("t2", title: "Agent was here")
        #expect(try await waits { model.tasks[TaskKey(project: "home", id: "t2")]?.title == "Agent was here" })
        #expect(board.items()["home/t1.md"] == saved)
        #expect(model.tasks[key]?.title == "My title")
        #expect(model.openTask == key)
        #expect(model.conflicts.isEmpty)
        #expect(model.notice == nil)
        #expect(!model.hasUnsavedEdits)
    }

    @Test("T05-26 Only one watch is active when start runs again after a failed start")
    func oneWatchAfterAFailedStart() async throws {
        let watches = WatchCounter()
        let root = board.root.appending(path: "board")
        let model = BoardModel(disk: BoardDisk(root: root), saveDelay: .seconds(60), changes: watches.changes)
        board.write("board", "x")
        await model.start()
        await model.start()
        try #require(model.loadError != nil)

        try remove("board")
        board.write("board/home/project.md", "---\nname: Home\n---\n")
        await model.start()
        #expect(model.loadError == nil)
        #expect(try await waits { watches.active == 1 })
        try await Task.sleep(for: .milliseconds(200))
        #expect(watches.active == 1)
        withExtendedLifetime(model) {}
    }

    @Test("T05-26 Changes show after a start that follows a failed start")
    func changesShowAfterASecondStart() async throws {
        let root = board.root.appending(path: "board")
        let model = BoardModel(disk: BoardDisk(root: root))
        board.write("board", "x")
        await model.start()
        try #require(model.loadError != nil)

        try remove("board")
        board.write("board/home/project.md", "---\nname: Home\n---\n")
        await model.start()
        try #require(model.loadError == nil)
        try await Task.sleep(for: .seconds(1))
        board.write("board/work/project.md", "---\nname: Work\n---\n")
        #expect(try await waits { model.projects.map(\.name) == ["Home", "Work"] })
    }
}

private final class WatchCounter: Sendable {
    private let count = Mutex(0)

    var active: Int { count.withLock { $0 } }

    @Sendable func changes(in root: URL) -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        count.withLock { $0 += 1 }
        continuation.onTermination = { [self] _ in count.withLock { $0 -= 1 } }
        return stream
    }
}
