@testable import ChhokBoardKit
import Foundation
import Synchronization
import Testing

@MainActor
@Suite(.mainActorLimit, .timeLimit(.minutes(2))) struct BoardModelWatchTests {
    private let board = TemporaryBoard()
    private let elsewhere = TemporaryBoard()
    private let key = TaskKey(project: "home", id: "t1")
    private let removedText = "The file of this task was removed"

    private func watchedModel(saveDelay: Duration = .seconds(60)) async throws -> BoardModel {
        let model = try await makeModel(board, saveDelay: saveDelay, changes: FolderWatcher.changes(in:))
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

    private func expect(
        _ isDone: () -> Bool, while holds: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        var isKept = true
        let ends = try await waits {
            isKept = isKept && holds()
            return isDone()
        }
        #expect(ends, "The expected state did not come", sourceLocation: sourceLocation)
        #expect(isKept, "The open work did not stay the same during the wait", sourceLocation: sourceLocation)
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

    @Test(
        "T05-46 Changes show live after a symbolic link comes back in the place of the Central Folder",
        arguments: [true, false]
    )
    func centralFolderComesBackAsALink(_ changesAtOnce: Bool) async throws {
        let watches = WatchCounter(FolderWatcher.changes(in:))
        let model = try await makeModel(board, changes: watches.changes)
        try await Task.sleep(for: .seconds(1))
        let real = elsewhere.root.appending(path: "real")
        try FileManager.default.moveItem(at: board.root, to: real)
        try #require(try await waits { model.loadError != nil })
        try FileManager.default.createSymbolicLink(at: board.root, withDestinationURL: real)
        try #require(try await waits { model.loadError == nil })
        if !changesAtOnce { try await Task.sleep(for: .seconds(1)) }

        for number in 1...2 {
            elsewhere.write("real/home/t1.md", "---\ntitle: Real \(number)\nstatus: To Do\n---\n")
            #expect(try await waits { model.tasks[key]?.title == "Real \(number)" }, "The real path is not live")
            writeTask("t1", title: "Link \(number)")
            #expect(try await waits { model.tasks[key]?.title == "Link \(number)" }, "The link path is not live")
        }
        #expect(model.loadError == nil)
        #expect(try await waits { watches.active == 1 })
    }

    @Test("T05-46 A Central Folder that comes back at the same path keeps its live changes and has one watch")
    func centralFolderComesBackTwice() async throws {
        let watches = WatchCounter(FolderWatcher.changes(in:))
        let model = try await makeModel(board, changes: watches.changes)
        try await Task.sleep(for: .seconds(1))
        let away = elsewhere.root.appending(path: "away")
        for number in 1...2 {
            try FileManager.default.moveItem(at: board.root, to: away)
            try #require(try await waits { model.loadError != nil })
            try FileManager.default.moveItem(at: away, to: board.root)
            try #require(try await waits { model.loadError == nil })
            writeTask("t1", title: "First \(number)")
            #expect(try await waits { model.tasks[key]?.title == "First \(number)" })
            try await Task.sleep(for: .milliseconds(500))
            writeTask("t1", title: "Second \(number)")
            #expect(try await waits { model.tasks[key]?.title == "Second \(number)" })
            #expect(try await waits { watches.active == 1 })
        }
    }

    @Test("T05-06 A change that arrives during a reload shows after a second reload")
    func reloadsAgainAfterAChangeDuringAReload() async throws {
        let (changes, reports) = AsyncStream<Void>.makeStream()
        try await changeDuringAReload(changes: { _ in changes }) { _ in reports.yield() }
    }

    @Test("T05-06 A reload that is asked for during a reload ends with the newest files")
    func secondReloadHasTheNewestFiles() async throws {
        var second: Task<String?, Never>?
        try await changeDuringAReload(changes: silentWatch) { model in
            second = Task {
                await model.reload()
                return model.tasks[key]?.title
            }
        }
        #expect(await second?.value == "Second")
    }

    private func changeDuringAReload(
        changes: @escaping @Sendable (URL) -> AsyncStream<Void>, askAgain: (BoardModel) -> Void
    ) async throws {
        let steps = DiskSteps(board) { $0.write("home/t1.md", "---\ntitle: Second\nstatus: To Do\n---\n") }
        let model = try await makeModel(board, disk: steps.disk, changes: changes)
        writeTask("t1", title: "First")
        let hold = Task { try await steps.run() }
        await steps.waitUntilHeld()
        defer { steps.release() }

        let reload = Task { await model.reload() }
        try #require(try await waits { model.runningReload != nil && !model.needsReload })
        var isQueued = false
        let write = Task {
            isQueued = true
            try await steps.run()
        }
        try #require(try await waits { isQueued })
        askAgain(model)
        try #require(try await waits { model.needsReload }, "Nothing asked for a second reload")

        steps.release()
        await reload.value
        #expect(model.tasks[key]?.title == "Second")
        try await hold.value
        try await write.value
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
        let model = try await makeModel(board, changes: FolderWatcher.changes(in:))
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
        let model = try await makeModel(board, changes: FolderWatcher.changes(in:))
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

    @Test(
        "T05-28 The open Task stays open without a message when its file is broken for a moment",
        arguments: ["---\ntitle: Hal", "broken", ""]
    )
    func brokenFileOfTheOpenTask(_ text: String) async throws {
        let model = try await watchedModel()
        model.openTask = key
        board.write("home/t1.md", text)
        #expect(try await waits { model.problems.map(\.path) == ["home/t1.md"] })
        #expect(model.notice == nil)
        writeTask("t1", title: "Complete")
        #expect(try await waits { model.problems.isEmpty && model.tasks[key]?.title == "Complete" })
        #expect(model.openTask == key)
        #expect(model.notice == nil)
    }

    @Test("T05-29 The open Task does not close and gives no message when the Central Folder is gone")
    func openTaskWithoutTheCentralFolder() async throws {
        let model = try await watchedModel()
        model.openTask = key
        let away = elsewhere.root.appending(path: "away")
        try FileManager.default.moveItem(at: board.root, to: away)
        try #require(try await waits { model.loadError != nil }, "A removed folder gives no error")
        #expect(model.openTask == key)
        #expect(model.notice == nil)

        try FileManager.default.moveItem(at: away, to: board.root)
        #expect(try await waits { model.loadError == nil })
        #expect(model.openTask == key)
        #expect(model.tasks[key] != nil)
        #expect(model.notice == nil)
    }

    @Test("T05-30 An unsaved edit stays while the Central Folder is gone, and is saved when the folder comes back")
    func editWithoutTheCentralFolder() async throws {
        let model = try await watchedModel(saveDelay: .milliseconds(100))
        model.setTitle("My title", for: key)
        let away = elsewhere.root.appending(path: "away")
        try FileManager.default.moveItem(at: board.root, to: away)
        try #require(try await waits { model.loadError != nil }, "A removed folder gives no error")
        try #require(try await waits { model.saveError != nil }, "A save without the folder gives no error")
        #expect(model.hasUnsavedEdits)
        #expect(model.tasks[key]?.title == "My title")
        try #require(!exists(board.root), "The app made an empty folder in place of the removed one")

        try FileManager.default.moveItem(at: away, to: board.root)
        #expect(try await waits { model.loadError == nil })
        #expect(model.tasks[key]?.title == "My title")
        #expect(try await waits { !model.hasUnsavedEdits && model.saveError == nil })
        #expect(model.conflicts.isEmpty)
        #expect(board.read("home/t1.md").contains("My title"))
    }

    @Test(
        "T05-31 The panel does not stay open without a Task after the save of a changed order of a removed file",
        arguments: [true, false]
    )
    func removedFileWithAChangedOrder(_ showsRemovalFirst: Bool) async throws {
        let model = try await watchedModel()
        model.openTask = key
        model.edit(key) { $0.order = 2500 }
        try remove("home/t1.md")
        if showsRemovalFirst {
            try remove("home/t2.md")
            #expect(try await waits { model.tasks[TaskKey(project: "home", id: "t2")] == nil })
        }
        await model.flush()

        let file = board.root.appending(path: "home/t1.md")
        #expect(try await waits {
            let isClosed = model.openTask == nil && model.notice?.text == removedText && model.tasks[key] == nil
            let isWritten = model.openTask == key && model.notice == nil && model.tasks[key] != nil && exists(file)
            return isClosed || isWritten
        })
    }

    @Test("T05-32 A removed Project folder closes its open Task with the message and opens a different page")
    func removedProjectOfTheOpenPage() async throws {
        let model = try await modelWithWork()
        model.page = .project("work")
        model.openTask = TaskKey(project: "work", id: "w1")
        try removeWork()
        #expect(try await waits { model.projects.map(\.id) == ["home"] })
        #expect(model.openTask == nil)
        #expect(model.notice?.text == removedText)
        #expect(model.page == .project("home"))
    }

    @Test("T05-32 A removed Project folder closes its open Task with the message on the page of all Projects")
    func removedProjectOfTheOpenTask() async throws {
        let model = try await modelWithWork()
        model.page = .all
        model.openTask = TaskKey(project: "work", id: "w1")
        try removeWork()
        #expect(try await waits { model.projects.map(\.id) == ["home"] })
        #expect(model.openTask == nil)
        #expect(model.notice?.text == removedText)
        #expect(model.page == .all)
    }

    @Test("T05-33 A Task that the person adds while a reload runs shows and stays open", arguments: [true, false])
    func addDuringAReload(_ reloadIsFirst: Bool) async throws {
        let model = try await watchedModel()
        let add: Task<Void, Never>
        let reload: Task<Void, Never>
        if reloadIsFirst {
            reload = Task { await model.reload() }
            await Task.yield()
            blockMainActor(for: 0.2)
            add = Task { await model.addTask(titled: "New", status: "To Do", in: "home") }
        } else {
            add = Task { await model.addTask(titled: "New", status: "To Do", in: "home") }
            await Task.yield()
            reload = Task { await model.reload() }
        }
        await add.value
        await reload.value
        let new = try #require(model.openTask)
        #expect(model.tasks[new]?.title == "New")

        try await Task.sleep(for: .milliseconds(500))
        writeTask("t2", title: "Agent was here")
        #expect(try await waits { model.tasks[TaskKey(project: "home", id: "t2")]?.title == "Agent was here" })
        #expect(model.openTask == new)
        #expect(model.tasks[new]?.title == "New")
        #expect(model.notice == nil)
    }

    @Test("T05-34 The watch ends when the model is released")
    func releasedModelEndsItsWatch() async throws {
        let watches = WatchCounter()
        weak var released: BoardModel?
        do {
            let model = BoardModel(
                disk: BoardDisk(root: board.root), saveDelay: .seconds(60), changes: watches.changes
            )
            await model.start()
            #expect(watches.active == 1)
            released = model
        }
        #expect(try await waits { released == nil && watches.active == 0 })
    }

    @Test(
        "T05-35 The page and the open Task are open again after project.md is half-written for a moment",
        arguments: [false, true]
    )
    func halfWrittenProjectFile(_ hasEdit: Bool) async throws {
        board.write("work/project.md", "---\nname: Work\n---\n")
        let model = try await watchedModel()
        model.page = .project("home")
        model.openTask = key
        if hasEdit { model.setTitle("My title", for: key) }
        let title = hasEdit ? "My title" : "Task t1"

        board.write("home/project.md", "---\nname: Ho")
        #expect(try await waits { model.problems.map(\.path) == ["home/project.md"] })
        #expect(model.notice == nil)

        board.write("home/project.md", "---\nname: Home\nicon: server\n---\n")
        #expect(try await waits {
            model.projects.first { $0.id == "home" }?.icon == "server" && model.openTask == key
        })
        #expect(model.problems.isEmpty)
        #expect(model.page == .project("home"))
        #expect(model.openTask == key)
        #expect(model.tasks[key]?.title == title)
        #expect(model.notice == nil)
        #expect(model.hasUnsavedEdits == hasEdit)

        await model.flush()
        #expect(model.openTask == key)
        #expect(model.conflicts.isEmpty)
        #expect(board.read("home/t1.md").contains("title: \(title)\n"))
    }

    @Test(
        "T05-36 The page and the typed title of a new Task stay while project.md is half-written",
        arguments: [true, false], ["---\nname: Ho", ""]
    )
    func quickAddDuringAHalfWrittenProjectFile(_ isOnlyProject: Bool, _ text: String) async throws {
        if !isOnlyProject { board.write("aside/project.md", "---\nname: Aside\n---\n") }
        let model = try await watchedModel()
        model.page = .project("home")
        model.startQuickAdd(to: "In Progress", in: "home")
        model.quickAdd?.title = "Call mom"
        let isKept = {
            model.page == .project("home")
                && model.projects.contains { $0.id == "home" }
                && model.columns(of: "home").map(\.status.name) == ["To Do", "In Progress", "Done"]
                && model.quickAdd?.title == "Call mom"
                && model.quickAdd?.status == "In Progress"
        }

        board.write("home/project.md", text)
        try await expect({ model.problems.map(\.path) == ["home/project.md"] }, while: isKept)
        board.write("work/project.md", "---\nname: Work\n---\n")
        try await expect({ model.projects.contains { $0.id == "work" } }, while: isKept)
        #expect(model.problems.map(\.path) == ["home/project.md"])

        board.write("home/project.md", "---\nname: Home\nicon: server\n---\n")
        try await expect({ model.projects.first { $0.id == "home" }?.icon == "server" }, while: isKept)
        #expect(model.problems.isEmpty)
        #expect(model.projects.count { $0.id == "home" } == 1)
        await model.submitQuickAdd()
        #expect(model.quickAdd == nil)
        #expect(model.columns(of: "home")[1].tasks.map(\.title) == ["Call mom"])
    }

    @Test(
        "T05-37 The last good version of the open Task stays while its file or project.md is half-written",
        arguments: ["home/t1.md", "home/project.md"], [Page.project("home"), .all]
    )
    func lastGoodVersionOfTheOpenTask(_ path: String, _ page: Page) async throws {
        let model = try await watchedModel()
        model.page = page
        model.openTask = key
        let good = try #require(model.tasks[key])
        let isKept = {
            model.tasks[key] == good && model.openTask == key && model.page == page && model.notice == nil
        }

        board.write(path, "---\ntitle: Hal")
        try await expect({ model.problems.map(\.path) == [path] }, while: isKept)
        board.write("work/project.md", "---\nname: Work\n---\n")
        try await expect({ model.projects.contains { $0.id == "work" } }, while: isKept)
        #expect(model.problems.map(\.path) == [path])

        writeTask("t1", title: "Complete", status: "Done")
        board.write("home/project.md", "---\nname: Home\n---\n")
        try await expect({ model.problems.isEmpty && model.tasks[key]?.title == "Complete" }, while: {
            model.tasks[key] != nil && model.openTask == key && model.page == page && model.notice == nil
        })
        #expect(model.columns(of: "home").map { $0.tasks.map(\.id) } == [["t2", "t3"], [], ["t1"]])
        #expect(!model.hasUnsavedEdits)
    }

    @Test("T05-37 Text that the person types while the file is half-written is saved when the file is complete")
    func editDuringAHalfWrittenFile() async throws {
        let model = try await watchedModel(saveDelay: .milliseconds(100))
        model.openTask = key
        board.write("home/t1.md", "---\ntitle: Hal")
        #expect(try await waits { model.problems.map(\.path) == ["home/t1.md"] })
        model.setDescription("My text\n", for: key)
        #expect(model.tasks[key]?.description == "My text\n")
        try #require(try await waits { model.saveError != nil }, "A save of a broken file gives no error")

        writeTask("t1", title: "Complete", more: "order: 1000\n")
        #expect(try await waits { model.problems.isEmpty && !model.hasUnsavedEdits })
        #expect(model.tasks[key]?.title == "Complete")
        #expect(model.tasks[key]?.description == "My text\n")
        #expect(model.conflicts.isEmpty)
        #expect(model.saveError == nil)
        #expect(board.read("home/t1.md").contains("title: Complete\n"))
        #expect(board.read("home/t1.md").contains("My text\n"))
    }

    @Test(
        "T05-37 T05-09 The open Task closes with a message when its half-written file or Project is removed",
        arguments: [("home/t1.md", "home/t1.md"), ("home/project.md", "home")]
    )
    func removedAfterAHalfWrittenFile(_ path: String, _ removed: String) async throws {
        board.write("work/project.md", "---\nname: Work\n---\n")
        let model = try await watchedModel()
        model.page = .project("home")
        model.openTask = key
        board.write(path, "---\ntitle: Hal")
        #expect(try await waits { model.problems.map(\.path) == [path] })
        try #require(model.openTask == key)

        try FileManager.default.moveItem(
            at: board.root.appending(path: removed), to: elsewhere.root.appending(path: "removed")
        )
        #expect(try await waits { model.openTask == nil })
        #expect(model.notice?.text == removedText)
        #expect(model.tasks[key] == nil)
        #expect(model.problems.isEmpty)
        #expect(model.page == .project(removed == "home" ? "work" : "home"))
        #expect(model.projects.map(\.id) == (removed == "home" ? ["work"] : ["home", "work"]))
    }

    @Test("T05-37 A half-written file of a Task or a Project that is not open leaves the board until it is complete")
    func halfWrittenFilesThatAreNotOpen() async throws {
        let model = try await modelWithWork()
        model.page = .project("home")
        model.openTask = key
        board.write("home/t2.md", "---\ntitle: Hal")
        board.write("work/project.md", "---\nname: Wo")
        #expect(try await waits { model.problems.map(\.path) == ["home/t2.md", "work/project.md"] })
        #expect(model.projects.map(\.id) == ["home"])
        #expect(Set(model.tasks.keys.map(\.id)) == ["t1", "t3"])
        #expect(model.openTask == key)

        writeTask("t2", title: "Complete")
        board.write("work/project.md", "---\nname: Work\n---\n")
        #expect(try await waits { model.problems.isEmpty && model.tasks.count == 4 })
        #expect(model.projects.map(\.id) == ["home", "work"])
    }

    @Test(
        "T05-38 All cards and the open counts of the open Project stay while its project.md is half-written",
        arguments: ["---\nname: Ho", ""]
    )
    func cardsDuringAHalfWrittenProjectFile(_ text: String) async throws {
        let model = try await modelWithWork()
        model.page = .project("home")
        writeTask("t5", title: "Finished", status: "Done")
        board.write("home/attachments/t1/x.png", "x")
        try #require(try await waits { model.tasks.count == 5 && model.attachments[key] != nil })
        try await Task.sleep(for: .seconds(1))
        let cards = model.columns(of: "home").map(\.tasks)
        let images = model.attachments[key]
        try #require(cards.map(\.count) == [3, 0, 1])
        try #require(images?.count == 1)
        let isKept = {
            model.columns(of: "home").map(\.tasks) == cards
                && model.attachments[key] == images
                && model.openCount(of: "home") == 3
                && model.openCount(of: nil) == 4
                && model.page == .project("home")
        }

        board.write("home/project.md", text)
        try await expect({ model.problems.map(\.path) == ["home/project.md"] }, while: isKept)
        board.write("work/w1.md", "---\ntitle: Agent was here\nstatus: To Do\n---\n")
        try await expect({
            model.tasks[TaskKey(project: "work", id: "w1")]?.title == "Agent was here"
        }, while: isKept)
        #expect(model.problems.map(\.path) == ["home/project.md"])

        writeTask("t2", title: "Changed", status: "In Progress")
        writeTask("t4", title: "Added", status: "Done")
        try remove("home/t3.md")
        board.write("home/project.md", "---\nname: Home\n---\n")
        #expect(try await waits { model.problems.isEmpty && model.tasks.count == 5 && model.openCount(of: "home") == 2 })
        #expect(model.columns(of: "home").map { $0.tasks.map(\.title) } == [["Task t1"], ["Changed"], ["Added", "Finished"]])
        #expect(model.openCount(of: nil) == 3)
        #expect(model.page == .project("home"))
        #expect(model.notice == nil)
    }

    @Test(
        "T05-40 An edit that could not be saved is saved without an action when the folder or the file is good again",
        arguments: [true, false]
    )
    func failedSaveIsRepeated(_ isFolder: Bool) async throws {
        let model = try await watchedModel(saveDelay: .milliseconds(100))
        let other = TaskKey(project: "home", id: "t2")
        let away = elsewhere.root.appending(path: "away")
        model.openTask = key
        if isFolder {
            try FileManager.default.moveItem(at: board.root, to: away)
            try #require(try await waits { model.loadError != nil })
        } else {
            board.write("home/t1.md", "---\ntitle: Hal")
            board.write("home/t2.md", "---\ntitle: Hal")
            try #require(try await waits { model.problems.count == 2 })
        }
        model.setDescription("My text\n", for: key)
        if isFolder { model.setDescription("Other text\n", for: other) }
        try #require(try await waits { model.saveError != nil })
        #expect(model.hasUnsavedEdits)

        if isFolder {
            try FileManager.default.moveItem(at: away, to: board.root)
        } else {
            writeTask("t1", title: "Complete")
            writeTask("t2", title: "Complete")
        }
        #expect(try await waits { !model.hasUnsavedEdits && model.saveError == nil })
        #expect(board.read("home/t1.md").contains("My text\n"))
        #expect(board.read("home/t2.md").contains("Other text\n") == isFolder)
        #expect(model.tasks[key]?.description == "My text\n")
        #expect(model.tasks[key]?.title == (isFolder ? "Task t1" : "Complete"))
        #expect(model.conflicts.isEmpty)
        #expect(model.openTask == key)
        #expect(model.notice == nil)
    }

    @Test(
        "T05-41 The page, the panel and the text stay when the Project folder of an unsaved edit is removed",
        arguments: [Page.project("home"), .all]
    )
    func removedProjectWithAnEdit(_ page: Page) async throws {
        board.write("work/project.md", "---\nname: Work\n---\n")
        let model = try await watchedModel(saveDelay: .milliseconds(100))
        let home = board.root.appending(path: "home")
        let away = elsewhere.root.appending(path: "home")
        model.page = page
        model.openTask = key
        model.setDescription("My text\n", for: key)
        let isKept = {
            model.page == page
                && model.openTask == key
                && model.tasks[key]?.description == "My text\n"
                && model.notice == nil
                && (page == .all || model.projects.contains { $0.id == "home" })
        }

        try FileManager.default.moveItem(at: home, to: away)
        try await expect({ model.saveError != nil }, while: isKept)
        for id in ["w1", "w2"] {
            board.write("work/\(id).md", "---\ntitle: Report\nstatus: To Do\n---\n")
            try await expect({ model.tasks[TaskKey(project: "work", id: id)] != nil }, while: isKept)
        }
        #expect(model.saveError != nil)
        #expect(model.hasUnsavedEdits)
        try #require(!exists(home), "The app made the Project folder again")

        try FileManager.default.moveItem(at: away, to: home)
        try await expect({ !model.hasUnsavedEdits && model.saveError == nil }, while: isKept)
        #expect(board.read("home/t1.md").contains("My text\n"))
        #expect(try await waits { model.tasks.count == 5 && model.projects.map(\.id) == ["home", "work"] })
        #expect(isKept())
        #expect(model.conflicts.isEmpty)
    }

    @Test(
        "T05-42 The Tag filter stays while the only file with the Tag cannot be read, and goes when the Tag is gone",
        arguments: ["home/t1.md", "home/project.md"]
    )
    func tagFilterDuringAHalfWrittenFile(_ path: String) async throws {
        let model = try await watchedModel()
        model.page = .all
        writeTask("t1", title: "Tagged", more: "tags: [bug]\n")
        try #require(try await waits { model.allTags == ["bug"] })
        model.filter = BoardFilter(search: "a", tag: "bug")
        let isKept = { model.filter == BoardFilter(search: "a", tag: "bug") }

        board.write(path, "---\ntitle: Hal")
        try await expect({ model.problems.map(\.path) == [path] }, while: isKept)
        board.write("work/project.md", "---\nname: Work\n---\n")
        try await expect({ model.projects.contains { $0.id == "work" } }, while: isKept)
        await model.flush()
        #expect(isKept())

        board.write("home/project.md", "---\nname: Home\n---\n")
        writeTask("t1", title: "Complete", more: "tags: [bug]\n")
        try await expect({ model.problems.isEmpty && model.tasks[key]?.title == "Complete" }, while: isKept)
        #expect(isKept())

        writeTask("t1", title: "Without a tag")
        #expect(try await waits { model.tasks[key]?.title == "Without a tag" })
        #expect(model.filter == BoardFilter(search: "a"))
    }

    enum TagEnd: CaseIterable {
        case agentRemovesTheTag, agentRemovesTheFile, personRemovesTheTag
    }

    @Test(
        "T05-45 The Tag filter goes when the last Task loses the Tag while an unrelated file is broken",
        arguments: ["home/readme.md", "aside/project.md"], TagEnd.allCases
    )
    func tagFilterNextToABrokenFile(_ broken: String, _ end: TagEnd) async throws {
        let model = try await modelWithTag(broken: broken)
        #expect(model.filter.tag == "bug")

        switch end {
        case .agentRemovesTheTag: writeTask("t1", title: "Without a tag")
        case .agentRemovesTheFile: try remove("home/t1.md")
        case .personRemovesTheTag:
            model.setTags("", for: key)
            await model.flush()
            #expect(model.filter == BoardFilter(search: "a"))
        }
        await model.reload()
        #expect(model.filter == BoardFilter(search: "a"))
        #expect(model.problems.map(\.path) == [broken])
    }

    enum BrokenEnd: CaseIterable {
        case hasTheTag, hasNoTag, isRemoved
    }

    @Test(
        "T05-45 T05-42 The Tag filter stays only while the file or the Project of its last Task is broken",
        arguments: ["home/t1.md", "home/project.md"], BrokenEnd.allCases
    )
    func tagFilterUntilTheBrokenFileIsGood(_ path: String, _ end: BrokenEnd) async throws {
        let unrelated = "aside/readme.md"
        board.write("aside/project.md", "---\nname: Aside\n---\n")
        let model = try await modelWithTag(broken: unrelated)
        board.write(path, "---\ntitle: Hal")
        for title in ["One", "Two", "Three"] {
            board.write("aside/a1.md", "---\ntitle: \(title)\nstatus: To Do\n---\n")
            await model.reload()
            #expect(model.filter == BoardFilter(search: "a", tag: "bug"))
            await model.flush()
            #expect(model.filter == BoardFilter(search: "a", tag: "bug"))
        }
        #expect(model.problems.map(\.path) == [unrelated, path])
        #expect(model.allTags.isEmpty)

        if end == .isRemoved {
            try remove(path == "home/t1.md" ? path : "home")
        } else {
            board.write("home/project.md", "---\nname: Home\n---\n")
            writeTask("t1", title: "Complete", more: end == .hasTheTag ? "tags: [bug]\n" : "")
        }
        for _ in 1...2 {
            await model.reload()
            #expect(model.filter == BoardFilter(search: "a", tag: end == .hasTheTag ? "bug" : nil))
        }
        #expect(model.problems.map(\.path) == [unrelated])
    }

    @Test("T05-45 A broken file whose last good version had no filtered Tag does not keep the Tag filter")
    func tagFilterNextToATaskThatLostItsTag() async throws {
        let model = try await modelWithTag(broken: nil)
        writeTask("t2", title: "Second", more: "tags: [Bug]\n")
        await model.reload()
        writeTask("t2", title: "Second")
        await model.reload()
        board.write("home/t2.md", "---\ntitle: Hal")
        await model.reload()
        #expect(model.filter.tag == "bug")

        writeTask("t1", title: "Without a tag")
        await model.reload()
        #expect(model.problems.map(\.path) == ["home/t2.md"])
        #expect(model.filter == BoardFilter(search: "a"))
    }

    @Test("T05-49 The Tag filter stays while the broken file has the Tag with a different letter case")
    func tagFilterWithADifferentLetterCase() async throws {
        let model = try await modelWithTag(broken: nil)
        writeTask("t2", title: "Second", more: "tags: [Bug]\n")
        await model.reload()
        model.filter.tag = "Bug"
        board.write("home/t1.md", "---\ntitle: Hal")
        await model.reload()
        writeTask("t2", title: "Second")
        for _ in 1...2 {
            await model.reload()
            #expect(model.filter == BoardFilter(search: "a", tag: "Bug"))
        }
        #expect(model.problems.map(\.path) == ["home/t1.md"])

        writeTask("t1", title: "Without a tag")
        await model.reload()
        #expect(model.filter == BoardFilter(search: "a"))
    }

    @Test("T05-49 The Tag filter goes when the person removes the last Tag while project.md of the page is broken")
    func tagFilterAfterTheLastTagIsRemoved() async throws {
        let model = try await modelWithTag(broken: nil)
        model.page = .project("home")
        board.write("home/project.md", "---\nname: Ho")
        await model.reload()
        #expect(model.filter == BoardFilter(search: "a", tag: "bug"))

        model.setTags("", for: key)
        await model.flush()
        #expect(!model.hasUnsavedEdits)
        #expect(model.filter == BoardFilter(search: "a"))
        await model.reload()
        #expect(model.problems.map(\.path) == ["home/project.md"])
        #expect(model.filter == BoardFilter(search: "a"))
    }

    private func modelWithTag(broken: String?) async throws -> BoardModel {
        let model = try await makeModel(board)
        model.page = .all
        writeTask("t1", title: "Tagged", more: "tags: [bug]\n")
        if let broken { board.write(broken, "# Notes\n") }
        await model.reload()
        try #require(model.allTags == ["bug"])
        try #require(model.problems.map(\.path) == (broken.map { [$0] } ?? []))
        model.filter = BoardFilter(search: "a", tag: "bug")
        return model
    }

    @Test(
        "T05-43 A new Task that the person types moves to the first Status when an Agent renames its Status",
        arguments: [("In Progress", "Ideas", "Ideas"), ("Done", "Ideas", "Done"), ("To Do", "Ideas", "Ideas")]
    )
    func renamedStatusDuringQuickAdd(_ status: String, _ first: String, _ expected: String) async throws {
        let model = try await watchedModel()
        model.page = .project("home")
        model.startQuickAdd(to: status, in: "home")
        model.quickAdd?.title = "Call mom"
        board.write("home/project.md", "---\nname: Home\nstatuses:\n  - \(first)\n  - Doing\n  - Done | green | closed\n---\n")
        try await expect({ model.columns(of: "home").first?.status.name == first }, while: {
            model.quickAdd?.title == "Call mom" && model.quickAdd?.project == "home"
        })
        #expect(model.quickAdd?.status == expected)
        #expect(model.quickAdd?.title == "Call mom")

        await model.submitQuickAdd()
        #expect(model.quickAdd == nil)
        let column = model.columns(of: "home").first { $0.status.name == expected }
        #expect(column?.tasks.contains { $0.title == "Call mom" } == true)
    }

    private func modelWithWork() async throws -> BoardModel {
        let model = try await makeModel(board, changes: FolderWatcher.changes(in:))
        board.write("work/project.md", "---\nname: Work\n---\n")
        board.write("work/w1.md", "---\ntitle: Report\nstatus: To Do\n---\n")
        await model.reload()
        try #require(model.tasks.count == 4)
        try await Task.sleep(for: .seconds(1))
        return model
    }

    private func removeWork() throws {
        try FileManager.default.moveItem(
            at: board.root.appending(path: "work"), to: elsewhere.root.appending(path: "work")
        )
    }
}

private final class DiskSteps: Sendable {
    let disk: BoardDisk
    private let isHeld: AsyncStream<Void>
    private let gate = DispatchSemaphore(value: 0)

    init(_ board: TemporaryBoard, afterTheFirstRead change: @escaping @Sendable (TemporaryBoard) -> Void) {
        let (isHeld, held) = AsyncStream<Void>.makeStream()
        let runs = Mutex(0)
        self.isHeld = isHeld
        disk = BoardDisk(root: board.root, newID: { [gate] used in
            let run = runs.withLock { $0 += 1; return $0 }
            if run == 1 {
                held.yield()
                _ = gate.wait(timeout: .now() + 60)
            } else {
                change(board)
            }
            return BoardTask.newID(avoiding: used)
        })
    }

    func run() async throws {
        _ = try await disk.createTask(titled: "Other", status: "Done", order: 1, in: "home")
    }

    func waitUntilHeld() async {
        for await _ in isHeld { break }
    }

    func release() {
        gate.signal()
    }
}

private final class WatchCounter: Sendable {
    private let count = Mutex(0)
    private let source: @Sendable (URL) -> AsyncStream<Void>

    init(_ source: @escaping @Sendable (URL) -> AsyncStream<Void> = { _ in AsyncStream.makeStream().stream }) {
        self.source = source
    }

    var active: Int { count.withLock { $0 } }

    @Sendable func changes(in root: URL) -> AsyncStream<Void> {
        let changes = source(root)
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        count.withLock { $0 += 1 }
        let reader = Task {
            for await change in changes { continuation.yield(change) }
        }
        continuation.onTermination = { [self] _ in
            reader.cancel()
            count.withLock { $0 -= 1 }
        }
        return stream
    }
}
