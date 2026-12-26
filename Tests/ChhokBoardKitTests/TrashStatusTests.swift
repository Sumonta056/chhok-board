@testable import ChhokBoardKit
import Foundation
import Synchronization
import Testing

private struct Change: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let status: String
    let run: @MainActor @Sendable (BoardModel) async throws -> Void
}

private let changes = [
    Change(testDescription: "rename", status: "Next") { try await $0.renameStatus("To Do", to: "Next", in: "home") },
    Change(testDescription: "remove", status: "Done") {
        try await $0.removeStatus("To Do", movingTasksTo: "Done", in: "home")
    },
]

@MainActor
@Suite(.mainActorLimit, .timeLimit(.minutes(1))) struct TrashStatusTests {
    private let board = TemporaryBoard()
    private let trash: TestTrash
    private let key = TaskKey(project: "home", id: "t1")

    init() {
        trash = TestTrash(board)
    }

    private func text(_ status: String, title: String = "Task t1", order: Int = 1000, extra: String = "") -> String {
        "---\ntitle: \(title)\nstatus: \(status)\norder: \(order)\n\(extra)---\n"
    }

    private func undo(in model: BoardModel) async throws {
        let undo = try #require(model.notice?.undo)
        await undo()
        await model.flush()
        await model.reload()
    }

    private func expectClean(_ model: BoardModel) {
        #expect(model.conflicts.isEmpty)
        #expect(!model.hasUnfinishedWork)
        #expect(!model.isMovingToTrash(key))
        #expect(model.saveError == nil)
    }

    private func expectUnknownStatus(_ model: BoardModel) {
        #expect(model.tasks[key]?.status == "To Do")
        #expect(model.hasUnknownStatus(key))
        #expect(model.columns(of: "home").first?.tasks.contains { $0.id == "t1" } == true)
    }

    @Test("T09-76 A Task comes back from the Trash with its unknown Status after a rename or a remove, and its file does not change",
          arguments: changes, [Page.project("home"), .all])
    fileprivate func undoAfterTheChange(_ change: Change, _ page: Page) async throws {
        let model = try await makeModel(board, disk: trash.disk)
        model.page = page
        model.edit(key) { $0.title = "Mine" }
        await model.trash(key)
        #expect(model.taskCount(of: "To Do", in: "home") == 2)
        try await change.run(model)
        #expect(model.taskCount(of: change.status, in: "home") == 2)
        #expect(!board.names(in: "home").contains("t1.md"))
        try await undo(in: model)

        #expect(board.read("home/t1.md") == text("To Do", title: "Mine"))
        #expect(model.openTask == key)
        expectUnknownStatus(model)
        expectClean(model)
    }

    @Test("T09-77 A change of the Status during the trash loses no Task and no edit, and a refused Task gets the new Status",
          arguments: changes, [false, true])
    fileprivate func changeDuringTheTrash(_ change: Change, _ isRefused: Bool) async throws {
        let model = try await makeModel(board, disk: trash.disk)
        model.edit(key) { $0.title = "Mine" }
        if isRefused { trash.refuse(.all) }
        trash.hold()
        let moving = Task { await model.trash(key) }
        let end = ContinuousClock.now + .seconds(20)
        while !trash.isBusy, .now < end { try await Task.sleep(for: .milliseconds(5)) }
        let wasBusy = trash.isBusy
        let changing = Task { try await change.run(model) }
        for _ in 0..<50 { await Task.yield() }
        model.edit(key) { $0.order = 7000 }
        trash.release()
        await moving.value
        try await changing.value
        try #require(wasBusy, "The Trash got no item")
        try await expectNothingIsLost(model, isRefused, status: change.status, isChangedFirst: false)
    }

    @Test("T09-77 A trash that waits behind a change of the Status loses no Task and no edit, and a refused Task gets the new Status",
          arguments: changes, [false, true])
    fileprivate func trashDuringTheChange(_ change: Change, _ isRefused: Bool) async throws {
        let model = try await makeModel(board, disk: trash.disk)
        model.edit(key) { $0.title = "Mine" }
        if isRefused { trash.refuse(.all) }
        let changing = Task { try await change.run(model) }
        while !model.isChangingProject { await Task.yield() }
        let moving = Task { await model.trash(key) }
        while !model.isMovingToTrash(key) { await Task.yield() }
        model.edit(key) { $0.order = 7000 }
        try await changing.value
        await moving.value
        try await expectNothingIsLost(model, isRefused, status: change.status, isChangedFirst: true)
    }

    private func expectNothingIsLost(
        _ model: BoardModel, _ isRefused: Bool, status: String, isChangedFirst: Bool
    ) async throws {
        await model.flush()
        await model.reload()
        expectClean(model)
        if isRefused {
            #expect(trash.items.isEmpty)
            #expect(model.tasks[key]?.status == status)
            #expect(board.read("home/t1.md") == text(status, title: "Mine", order: 7000))
            return
        }
        #expect(model.tasks[key] == nil)
        #expect(!board.names(in: "home").contains("t1.md"), "The file comes back by itself")
        #expect(trash.items.map(\.lastPathComponent) == ["t1.md"])
        try await undo(in: model)
        #expect(board.read("home/t1.md") == text(isChangedFirst ? status : "To Do", title: "Mine", order: 7000))
        #expect(model.openTask == key)
        if isChangedFirst { #expect(model.tasks[key]?.status == status) } else { expectUnknownStatus(model) }
        expectClean(model)
    }

    @Test("T09-78 The open Task with a broken file keeps the selected Status after the Trash and Undo, and its file gets it after the repair",
          arguments: ["In Progress", "Done"])
    func brokenTaskKeepsTheSelectedStatus(_ target: String) async throws {
        let model = try await makeModel(board, disk: trash.disk)
        model.openTask = key
        let broken = text("To Do", extra: "<<<<<<< HEAD\n")
        board.write("home/t1.md", broken)
        await model.reload()
        try await model.removeStatus("To Do", movingTasksTo: target, in: "home")
        await model.trash(key)
        #expect(model.tasks[key] == nil)
        try await undo(in: model)
        #expect(model.openTask == key)
        #expect(model.tasks[key]?.status == target)
        #expect(board.read("home/t1.md") == broken)

        board.write("home/t1.md", text("To Do"))
        await model.reload()
        await model.flush()
        #expect(board.read("home/t1.md") == text(target))
        #expect(model.tasks[key]?.status == target)
        expectClean(model)
    }

    @Test("T09-82 The selected Status of an open broken Task stays when a different Task without an order moves during the trash",
          arguments: [false, true])
    func neighbourMovesDuringTheTrash(_ isRefused: Bool) async throws {
        let model = try await modelWithoutOrders()
        if isRefused { trash.refuse(.all) }
        trash.hold()
        let moving = Task { await model.trash(key) }
        let end = ContinuousClock.now + .seconds(20)
        while !trash.isBusy, .now < end { try await Task.sleep(for: .milliseconds(5)) }
        let wasBusy = trash.isBusy
        let order = model.tasks[key]?.order
        model.move(TaskKey(project: "home", id: "t2"), to: "In Progress", before: nil)
        let newOrder = model.tasks[key]?.order
        trash.release()
        await moving.value
        try #require(wasBusy, "The Trash got no item")
        try #require(order == nil && newOrder != nil, "The move does not change the broken Task")
        if !isRefused { try await undoOnly(in: model) }
        try await expectSelectedStatusAfterTheRepair(model)
    }

    @Test("T09-82 The selected Status of an open broken Task stays when its file is repaired while the trash starts")
    func repairWhileTheTrashStarts() async throws {
        let model = try await modelWithoutOrders()
        let stop = DiskStop()
        Task { await trash.disk.wait(for: stop) }
        try await waits { stop.isBusy }
        board.write("home/t1.md", textWithoutOrder())
        let loading = Task { await model.reload() }
        for _ in 0..<50 { await Task.yield() }
        trash.hold()
        let moving = Task { await model.trash(key) }
        for _ in 0..<50 { await Task.yield() }
        stop.release()
        try await waits { trash.isBusy && model.drafts[key] != nil }
        trash.release()
        await moving.value
        await loading.value
        try await undoOnly(in: model)
        try await expectSelectedStatusAfterTheRepair(model)
    }

    @Test("T10-28 The title of an Agent stays after Undo and a repair when its file was correct for a moment while the trash started")
    func titleOfTheAgentStaysAfterUndo() async throws {
        let model = try await makeModel(board, disk: trash.disk)
        model.openTask = key
        board.write("home/t1.md", text("To Do", extra: "<<<<<<< HEAD\n"))
        await model.reload()
        try #require(model.isBroken(key))
        try #require(model.tasks[key]?.title == "Task t1")

        let stop = DiskStop()
        Task { await trash.disk.wait(for: stop) }
        try await waits { stop.isBusy }
        board.write("home/t1.md", text("To Do", title: "Title of the Agent"))
        let loading = Task { await model.reload() }
        for _ in 0..<50 { await Task.yield() }
        trash.hold()
        let moving = Task { await model.trash(key) }
        for _ in 0..<50 { await Task.yield() }
        stop.release()
        try await waits { trash.isBusy && model.tasks[key]?.title == "Title of the Agent" }
        let broken = text("To Do", title: "Title of the Agent", extra: "<<<<<<< HEAD\n")
        board.write("home/t1.md", broken)
        model.edit(key) { $0.order = 7000 }
        trash.release()
        await moving.value
        await loading.value
        try #require(model.tasks[key] == nil)

        try await undoOnly(in: model)
        #expect(board.read("home/t1.md") == broken)
        #expect(model.tasks[key]?.title == "Title of the Agent")
        board.write("home/t1.md", text("To Do", title: "Title of the Agent"))
        await model.reload()
        await model.flush()
        await model.reload()
        #expect(board.read("home/t1.md").contains("title: Title of the Agent\nstatus: To Do\n"))
        #expect(model.tasks[key]?.title == "Title of the Agent")
        expectClean(model)
    }

    @Test("T10-29 A new order of a broken Task during the trash is saved after Undo and a repair")
    func orderOfABrokenTaskStaysAfterUndo() async throws {
        let model = try await makeModel(board, disk: trash.disk)
        model.openTask = key
        board.write("home/t1.md", text("To Do", extra: "<<<<<<< HEAD\n"))
        await model.reload()
        trash.hold()
        let moving = Task { await model.trash(key) }
        try await waits { trash.isBusy }
        model.edit(key) { $0.order = 7000 }
        trash.release()
        await moving.value
        try #require(model.tasks[key] == nil)

        try await undoOnly(in: model)
        #expect(model.tasks[key]?.order == 7000)
        board.write("home/t1.md", text("To Do", title: "Title of the Agent"))
        await model.reload()
        await model.flush()
        await model.reload()
        #expect(board.read("home/t1.md") == text("To Do", title: "Title of the Agent", order: 7000))
        #expect(model.tasks[key]?.order == 7000)
        expectClean(model)
    }

    @Test("T10-36 After the Trash, a rename and Undo, a conflict in status shows the new name",
          arguments: ["Done", "In Progress"])
    func conflictAfterUndoShowsTheNewName(_ renamed: String) async throws {
        let model = try await makeModel(board, disk: trash.disk)
        board.write("home/t1.md", text("In Progress"))
        model.setStatus("Done", for: key)
        await model.flush()
        try #require(model.conflicts[key]?.fields == [.status])
        await model.trash(key)
        try #require(model.tasks[key] == nil)
        try await model.renameStatus(renamed, to: "Next", in: "home")
        try await undo(in: model)

        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [.status])
        #expect(conflict.mine.status == (renamed == "Done" ? "Next" : "Done"))
        #expect(conflict.theirs.status == (renamed == "In Progress" ? "Next" : "In Progress"))
        #expect(board.read("home/t1.md") == text("In Progress"))
        #expect(!model.hasUnsavedEdits)
    }

    @Test("T10-60 A Status that gets a new name or goes away while the Task is in the Trash is the same in the question, the file and the panel",
          arguments: [false, true], [Side.mine, .theirs])
    func answerAfterTheStatusChangedInTheTrash(isRemoved: Bool, _ side: Side) async throws {
        let model = try await makeModel(board, disk: trash.disk)
        board.write("home/t1.md", text("In Progress"))
        model.setStatus("Done", for: key)
        await model.flush()
        try #require(model.conflicts[key]?.fields == [.status])
        await model.trash(key)
        try #require(model.tasks[key] == nil)
        if isRemoved {
            try await model.removeStatus("In Progress", movingTasksTo: "To Do", in: "home")
        } else {
            try await model.renameStatus("In Progress", to: "Doing", in: "home")
        }
        try await undo(in: model)
        let conflict = try #require(model.conflicts[key])
        #expect(conflict.mine.status == "Done")
        #expect(conflict.theirs.status == (isRemoved ? "To Do" : "Doing"))

        await model.resolve(key, choosing: [.status: side])
        let shown = side == .mine ? conflict.mine.status : conflict.theirs.status
        for _ in 0..<2 {
            #expect(board.read("home/t1.md").contains("status: \(shown)\n"), "The file has a different Status than the question")
            #expect(model.tasks[key]?.status == shown)
            #expect(!model.hasUnknownStatus(key))
            #expect(model.actionError == nil)
            expectClean(model)
            await model.flush()
            await model.reload()
        }
    }

    private func textWithoutOrder(_ extra: String = "") -> String {
        "---\ntitle: Task t1\nstatus: To Do\n\(extra)---\n"
    }

    private func modelWithoutOrders() async throws -> BoardModel {
        let model = try await makeModel(board, disk: trash.disk)
        for id in ["t2", "t3"] { board.write("home/\(id).md", "---\ntitle: Task \(id)\nstatus: In Progress\n---\n") }
        board.write("home/t1.md", textWithoutOrder())
        await model.reload()
        model.openTask = key
        board.write("home/t1.md", textWithoutOrder("<<<<<<< HEAD\n"))
        await model.reload()
        try await model.removeStatus("To Do", movingTasksTo: "In Progress", in: "home")
        try #require(model.tasks[key]?.status == "In Progress")
        try #require(!model.hasUnsavedEdits)
        return model
    }

    private func waits(until isTrue: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(20)
        while !isTrue(), .now < end { try await Task.sleep(for: .milliseconds(5)) }
        try #require(isTrue(), "The disk is not in the expected state")
    }

    private func undoOnly(in model: BoardModel) async throws {
        let undo = try #require(model.notice?.undo)
        await undo()
    }

    private func expectSelectedStatusAfterTheRepair(_ model: BoardModel) async throws {
        #expect(model.tasks[key]?.status == "In Progress")
        board.write("home/t1.md", textWithoutOrder())
        await model.reload()
        await model.flush()
        await model.reload()
        #expect(board.read("home/t1.md").contains("title: Task t1\n"))
        #expect(board.read("home/t1.md").contains("status: In Progress\n"))
        #expect(model.tasks[key]?.status == "In Progress")
        #expect(!model.hasUnknownStatus(key))
        expectClean(model)
    }

    @Test("T09-79 The app has unfinished work until a rename or a remove of a Status has changed all files", arguments: changes)
    fileprivate func finishWorkWaitsForTheChange(_ change: Change) async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        #expect(!model.hasUnfinishedWork)
        var changing: Task<Void, any Error>?
        var finish: Task<[String], Never>?
        var isFinished = false
        try await held.whileBusy {
            changing = Task { try await change.run(model) }
            for _ in 0..<50 { await Task.yield() }
            #expect(model.hasUnfinishedWork)
            #expect(!model.hasUnsavedEdits)
            finish = Task {
                await model.finishWork()
                isFinished = true
                #expect(!model.hasUnfinishedWork)
                return ["t1", "t2", "t3"].map { board.read("home/\($0).md") } + [board.read("home/project.md")]
            }
            for _ in 0..<50 { await Task.yield() }
            #expect(!isFinished)
        }
        let files = try #require(await finish?.value)
        #expect(files.dropLast().allSatisfy { $0.contains("status: \(change.status)\n") })
        #expect(files.last?.contains("To Do") == false)
        #expect(files.last?.contains("- \(change.status) |") == true)
        try await changing?.value
        #expect(!model.hasUnfinishedWork)
    }
}

private final class DiskStop: Sendable {
    private let state = Mutex(false)
    private let gate = DispatchSemaphore(value: 0)

    var isBusy: Bool { state.withLock { $0 } }

    func wait() {
        state.withLock { $0 = true }
        if gate.wait(timeout: .now() + 20) == .timedOut { Issue.record("The test did not release the disk in time") }
    }

    func release() {
        gate.signal()
    }
}

private extension BoardDisk {
    func wait(for stop: DiskStop) { stop.wait() }
}
