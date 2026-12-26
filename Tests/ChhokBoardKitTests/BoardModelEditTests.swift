@testable import ChhokBoardKit
import Foundation
import Testing

final class HeldDisk: Sendable {
    let disk: BoardDisk
    private let isBusy: AsyncStream<Void>
    private let gate = DispatchSemaphore(value: 0)

    init(_ board: TemporaryBoard) {
        let (isBusy, busy) = AsyncStream<Void>.makeStream()
        self.isBusy = isBusy
        disk = BoardDisk(root: board.root, newID: { [gate] used in
            busy.yield()
            if gate.wait(timeout: .now() + 20) == .timedOut { Issue.record("The test did not release the disk in time") }
            return BoardTask.newID(avoiding: used)
        })
    }

    @MainActor
    func whileBusy(_ action: () async -> Void) async throws {
        let other = Task { try await disk.createTask(titled: "Other", status: "Done", order: 1, in: "home") }
        for await _ in isBusy { break }
        await action()
        gate.signal()
        _ = try await other.value
    }
}

private struct Fault: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let start: @Sendable (TemporaryBoard) -> Void
    let end: @Sendable (TemporaryBoard) -> Void
}

private let original = "---\ntitle: Task t1\nstatus: To Do\norder: 1000\n---\n"

private let faults = [
    Fault(
        testDescription: "broken file",
        start: { $0.write("home/t1.md", "broken") },
        end: { $0.write("home/t1.md", original) }
    ),
    Fault(
        testDescription: "read-only file",
        start: { $0.setPermissions(0o444, of: "home/t1.md") },
        end: { $0.setPermissions(0o644, of: "home/t1.md") }
    ),
    Fault(
        testDescription: "read-only folder",
        start: { $0.setPermissions(0o500, of: "home") },
        end: { $0.setPermissions(0o755, of: "home") }
    ),
]

@MainActor
@Suite(.mainActorLimit, .serialized, .timeLimit(.minutes(1))) struct BoardModelEditTests {
    private let board = TemporaryBoard()
    private let path = "home/t1.md"
    private let key = TaskKey(project: "home", id: "t1")

    private func changeOnDisk(_ old: String, _ new: String) throws {
        let text = board.read(path)
        try #require(text.contains(old))
        board.write(path, text.replacingOccurrences(of: old, with: new))
    }

    private func onDisk(_ key: TaskKey) async throws -> BoardTask {
        let snapshot = try await BoardDisk(root: board.root).load()
        return try #require(snapshot.tasks[key])
    }

    private func letOthersRun() async {
        for _ in 0..<50 { await Task.yield() }
    }

    private func startFlush(_ model: BoardModel) async -> Task<String, Never> {
        let flush = Task {
            await model.flush()
            return board.read(path)
        }
        await letOthersRun()
        return flush
    }

    private func wait(until isTrue: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(20)
        while !isTrue(), .now < end { try await Task.sleep(for: .milliseconds(5)) }
        try #require(isTrue())
    }

    @Test("T04-02 A conflict keeps the version of the person, shows the value on disk, and does not change the file")
    func conflictKeepsBothVersions() async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.description = "Mine\n" }
        let mine = try #require(model.tasks[key])
        board.write(path, original + "\nTheirs\n")
        let before = board.items()
        await model.flush()

        let conflict = try #require(model.conflicts[key])
        #expect(conflict.key == key)
        #expect(conflict.fields == [.description])
        #expect(conflict.mine == mine)
        #expect(conflict.theirs.description == "Theirs\n")
        #expect(conflict.mineText.contains("Mine"))
        #expect(model.tasks[key]?.description == "Theirs\n")
        #expect(model.saveError == nil)
        #expect(board.items() == before)

        await model.flush()
        await model.reload()
        #expect(model.tasks[key]?.description == "Theirs\n")
        #expect(model.conflicts == [key: conflict])
        #expect(board.items() == before)
    }

    @Test("T04-02 A conflict stays after a later edit of a different field, and that edit is saved")
    func conflictStaysAfterALaterEdit() async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.title = "Mine" }
        try changeOnDisk("title: Task t1", "title: Theirs")
        await model.flush()
        let conflict = try #require(model.conflicts[key])

        model.edit(key) { $0.status = "Done" }
        await model.flush()
        #expect(model.conflicts == [key: conflict])
        #expect(model.tasks[key]?.title == "Theirs")
        #expect(board.read(path) == original
            .replacingOccurrences(of: "Task t1", with: "Theirs")
            .replacingOccurrences(of: "To Do", with: "Done"))
    }

    @Test("T04-10 A file that becomes broken stays as it is, and the edit stays visible after a reload")
    func brokenFileKeepsTheEdit() async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.title = "Mine" }
        board.write(path, "broken")
        let before = board.items()
        await model.flush()
        #expect(try #require(model.saveError).isEmpty == false)
        #expect(model.tasks[key]?.title == "Mine")
        #expect(model.conflicts.isEmpty)

        await model.reload()
        #expect(model.tasks[key]?.title == "Mine")
        #expect(board.items() == before)
    }

    @Test("T04-10 A save that starts by itself also reports a broken file and keeps the edit")
    func automaticSaveReportsABrokenFile() async throws {
        let model = try await makeModel(board, saveDelay: .zero)
        board.write(path, "broken")
        let before = board.items()
        model.edit(key) { $0.title = "Mine" }
        try await wait { model.saveError != nil }
        #expect(model.tasks[key]?.title == "Mine")
        #expect(board.items() == before)
    }

    @Test("T04-11 Without write permission there is a save error, the file stays, and the edit stays in memory",
          arguments: faults.dropFirst())
    private func noWritePermission(_ fault: Fault) async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.title = "Mine" }
        fault.start(board)
        defer { fault.end(board) }
        await model.flush()
        #expect(try #require(model.saveError).isEmpty == false)
        #expect(model.tasks[key]?.title == "Mine")
        #expect(model.conflicts.isEmpty)
        #expect(board.read(path) == original)
    }

    @Test("T04-12 After the cause of an error goes away, flush saves the edit and clears the error", arguments: faults)
    private func saveAfterAnError(_ fault: Fault) async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.title = "Mine" }
        fault.start(board)
        await model.flush()
        fault.end(board)
        try #require(model.saveError != nil)

        await model.flush()
        #expect(model.saveError == nil)
        #expect(model.tasks[key]?.title == "Mine")
        #expect(board.read(path) == original.replacingOccurrences(of: "Task t1", with: "Mine"))
    }

    @Test("T04-12 The next edit after an error saves the earlier edit too", arguments: faults)
    private func nextEditSavesTheEarlierEdit(_ fault: Fault) async throws {
        let model = try await makeModel(board, saveDelay: .zero)
        fault.start(board)
        model.edit(key) { $0.title = "Mine" }
        try await wait { model.saveError != nil }
        fault.end(board)

        model.edit(key) { $0.status = "Done" }
        try await wait { model.saveError == nil }
        await model.flush()
        #expect(model.saveError == nil)
        #expect(board.read(path) == original
            .replacingOccurrences(of: "Task t1", with: "Mine")
            .replacingOccurrences(of: "To Do", with: "Done"))
    }

    @Test("T04-13 Quick edits do not write until the save, and the save has the last value")
    func quickEditsAreOneSave() async throws {
        let model = try await makeModel(board)
        let before = board.items()
        for title in ["N", "Ne", "New", "New title"] {
            model.edit(key) { $0.title = title }
            #expect(model.tasks[key]?.title == title)
            await letOthersRun()
        }
        #expect(board.items() == before)

        await model.flush()
        #expect(board.read(path) == original.replacingOccurrences(of: "Task t1", with: "New title"))
        let after = board.items()
        await model.flush()
        #expect(board.items() == after)
    }

    @Test("T04-46 One edit with the default delay is in the file in less than one second")
    func defaultDelayIsShort() async throws {
        _ = try await makeModel(board)
        let model = BoardModel(disk: BoardDisk(root: board.root))
        await model.start()
        var fastest = Duration.seconds(60)
        for attempt in 1...5 where fastest >= .seconds(1) {
            await model.flush()
            let start = ContinuousClock.now
            model.edit(key) { $0.title = "Try \(attempt)" }
            try await wait { board.read(path).contains("title: Try \(attempt)\n") }
            fastest = min(fastest, ContinuousClock.now - start)
        }
        #expect(fastest < .seconds(1))
        #expect(model.saveError == nil)
    }

    @Test("T04-14 Text that the person types during a save is in the file when flush ends")
    func typingDuringASaveIsKept() async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        var flushes: [Task<String, Never>] = []
        try await held.whileBusy {
            model.edit(key) { $0.description = "O" }
            flushes.append(await startFlush(model))
            for text in ["On", "One", "One\n\nTwo"] {
                model.edit(key) { $0.description = text }
                #expect(model.tasks[key]?.description == text)
            }
            flushes.append(await startFlush(model))
        }
        for flush in flushes {
            #expect(await flush.value.contains("One\n\nTwo"))
        }
        #expect(try await onDisk(key).description == "One\n\nTwo")
        #expect(model.tasks[key]?.description == "One\n\nTwo")
        #expect(model.conflicts.isEmpty)
        #expect(model.saveError == nil)
    }

    @Test("T04-14 An edit during a save that starts by itself is saved, and other fields of the first edit stay")
    func editDuringAnAutomaticSave() async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk, saveDelay: .zero)
        try await held.whileBusy {
            model.edit(key) { $0.title = "First" }
            await letOthersRun()
            model.edit(key) { $0.tags = ["Bug"] }
        }
        try await wait { board.read(path).contains("Bug") }
        let task = try await onDisk(key)
        #expect(task.title == "First")
        #expect(task.tags == ["Bug"])
        #expect(model.tasks[key]?.title == "First")
        #expect(model.tasks[key]?.tags == ["Bug"])
    }

    @Test("T04-15 The change of an Agent during a save stays, also when the person continues to type",
          arguments: [false, true])
    func agentChangesDuringASave(_ continues: Bool) async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        var flush: Task<String, Never>?
        try await held.whileBusy {
            model.edit(key) { $0.title = "Mine" }
            flush = await startFlush(model)
            board.write(path, original.replacingOccurrences(of: "To Do", with: "In Progress"))
            if continues { model.edit(key) { $0.title = "Mine too" } }
        }
        _ = await flush?.value
        let title = continues ? "Mine too" : "Mine"
        #expect(board.read(path) == original
            .replacingOccurrences(of: "To Do", with: "In Progress")
            .replacingOccurrences(of: "Task t1", with: title))
        #expect(model.tasks[key] == (try await onDisk(key)))
        #expect(model.conflicts.isEmpty)
        #expect(model.saveError == nil)
    }

    @Test("T04-15 After a save, the person can change the field that an Agent changed before it")
    func baseIsNewAfterASave() async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.title = "Mine" }
        try changeOnDisk("status: To Do", "status: In Progress")
        await model.flush()
        #expect(model.tasks[key]?.status == "In Progress")

        model.edit(key) { $0.status = "To Do" }
        await model.flush()
        #expect(model.conflicts.isEmpty)
        #expect(board.read(path) == original.replacingOccurrences(of: "Task t1", with: "Mine"))
    }

    @Test("T04-16 A fresh edit is on disk when flush ends, and not before")
    func flushWritesAFreshEdit() async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.title = "New title" }
        #expect(model.tasks[key]?.title == "New title")
        #expect(board.read(path) == original)
        await model.flush()
        #expect(board.read(path) == original.replacingOccurrences(of: "Task t1", with: "New title"))
        #expect(model.tasks[key]?.title == "New title")
        #expect(model.saveError == nil)
    }

    @Test("T04-16 Flush saves the edits of all Tasks")
    func flushSavesAllTasks() async throws {
        let model = try await makeModel(board)
        let keys = ["t1", "t2", "t3"].map { TaskKey(project: "home", id: $0) }
        for key in keys { model.edit(key) { $0.title = "New \(key.id)" } }
        await model.flush()
        for key in keys { #expect(try await onDisk(key).title == "New \(key.id)") }
    }

    @Test("T04-16 Flush waits for a save that already runs")
    func flushWaitsForARunningSave() async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk, saveDelay: .zero)
        var flush: Task<String, Never>?
        try await held.whileBusy {
            model.edit(key) { $0.title = "New title" }
            await letOthersRun()
            flush = await startFlush(model)
        }
        #expect(await flush?.value.contains("title: New title\n") == true)
    }

    @Test("T04-16 Flush without an edit writes nothing")
    func nothingToSave() async throws {
        let model = try await makeModel(board)
        let before = board.items()
        await model.flush()
        #expect(model.saveError == nil)
        #expect(board.items() == before)
    }

    @Test("T04-45 An edit of a Task that does not exist changes nothing and makes no file")
    func editOfAMissingTask() async throws {
        let model = try await makeModel(board)
        let before = board.items()
        let tasks = model.tasks
        model.edit(TaskKey(project: "home", id: "gone")) { $0.title = "Mine" }
        model.edit(TaskKey(project: "gone", id: "t1")) { $0.title = "Mine" }
        await model.flush()
        #expect(model.tasks == tasks)
        #expect(model.saveError == nil)
        #expect(board.items() == before)
    }

    @Test("T04-17 A reload keeps an unsaved edit, and the save takes the change of an Agent")
    func reloadKeepsAnUnsavedEditAndTakesOtherChanges() async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.title = "Mine" }
        try changeOnDisk("status: To Do", "status: In Progress")
        board.write("home/t2.md", "---\ntitle: Theirs\nstatus: Done\n---\n")
        await model.reload()
        #expect(model.tasks[key]?.title == "Mine")
        #expect(model.tasks[TaskKey(project: "home", id: "t2")]?.title == "Theirs")

        await model.flush()
        #expect(model.tasks[key]?.title == "Mine")
        #expect(model.tasks[key]?.status == "In Progress")
        #expect(model.conflicts.isEmpty)
        #expect(model.tasks[key] == (try await onDisk(key)))
    }

    @Test("T04-17 A reload after an Agent removes the file keeps the edit, and the save writes the file again")
    func reloadKeepsTheEditOfARemovedFile() async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.title = "Mine" }
        try FileManager.default.removeItem(at: board.root.appending(path: path))
        await model.reload()
        #expect(model.tasks[key]?.title == "Mine")
        await model.flush()
        #expect(model.saveError == nil)
        #expect(try await onDisk(key).title == "Mine")
    }

    @Test("T04-17 An edit during a reload stays visible, also when flush starts before the reload ends",
          arguments: [false, true])
    func editDuringAReload(_ flushes: Bool) async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        var reload: Task<Void, Never>?
        var flush: Task<String, Never>?
        try await held.whileBusy {
            reload = Task { await model.reload() }
            await letOthersRun()
            model.edit(key) { $0.title = "Mine" }
            if flushes { flush = await startFlush(model) }
        }
        await reload?.value
        _ = await flush?.value
        #expect(model.tasks[key]?.title == "Mine")
        await model.flush()
        #expect(model.tasks[key]?.title == "Mine")
        #expect(try await onDisk(key).title == "Mine")
    }

    @Test("T04-34 A field that the person changes and sets back keeps the change of an Agent",
          arguments: [false, true], [false, true])
    func fieldIsSetBack(_ reloads: Bool, _ changesOther: Bool) async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.title = "Mine" }
        try changeOnDisk("title: Task t1", "title: Theirs")
        if reloads { await model.reload() }
        model.edit(key) {
            $0.title = "Task t1"
            if changesOther { $0.status = "Done" }
        }
        await model.flush()
        #expect(model.conflicts.isEmpty)
        #expect(model.saveError == nil)
        #expect(board.read(path) == original
            .replacingOccurrences(of: "Task t1", with: "Theirs")
            .replacingOccurrences(of: "To Do", with: changesOther ? "Done" : "To Do"))
        await model.reload()
        #expect(model.tasks[key]?.title == "Theirs")
    }

    @Test("T04-40 A removed Project folder gives a save error and no new folder, and the edit stays for a later save")
    func removedProjectFolder() async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.title = "Mine" }
        try FileManager.default.removeItem(at: board.root.appending(path: "home"))
        await model.flush()
        #expect(try #require(model.saveError).isEmpty == false)
        #expect(model.tasks[key]?.title == "Mine")
        #expect(board.names(in: "") == guideFiles)

        board.write("home/project.md", "---\nname: Home\n---\n")
        board.write(path, original)
        await model.flush()
        #expect(model.saveError == nil)
        #expect(board.read(path) == original.replacingOccurrences(of: "Task t1", with: "Mine"))
    }

    @Test("T04-41 A conflict in a field that the person continues to type in keeps the disk value and the last text",
          arguments: [false, true])
    func typingDuringAConflict(_ changesOther: Bool) async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        let theirs = original.replacingOccurrences(of: "Task t1", with: "Theirs")
        var flush: Task<String, Never>?
        try await held.whileBusy {
            model.edit(key) { $0.title = "M" }
            flush = await startFlush(model)
            board.write(path, theirs)
            for title in ["Mi", "Mine"] { model.edit(key) { $0.title = title } }
            if changesOther { model.edit(key) { $0.status = "Done" } }
        }
        _ = await flush?.value
        await model.flush()

        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [.title])
        #expect(conflict.mine.title == "Mine")
        #expect(conflict.mineText.contains("title: Mine\n"))
        #expect(conflict.theirs.title == "Theirs")
        #expect(model.tasks[key]?.title == "Theirs")
        #expect(model.saveError == nil)
        #expect(board.read(path) == theirs.replacingOccurrences(of: "To Do", with: changesOther ? "Done" : "To Do"))
        #expect(model.tasks[key] == (try await onDisk(key)))
    }

    @Test("T04-41 Text that the save cleans while the person continues to type is no conflict")
    func cleanedTextIsNoConflict() async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        var flush: Task<String, Never>?
        try await held.whileBusy {
            model.edit(key) { $0.description = "One\r\n" }
            flush = await startFlush(model)
            model.edit(key) { $0.description = "One\r\nTwo\r\n" }
        }
        _ = await flush?.value
        #expect(model.conflicts.isEmpty)
        #expect(model.saveError == nil)
        #expect(try await onDisk(key).description == "One\nTwo\n")
    }

    @Test("T04-48 Text in a field that an Agent changed, typed during the save of a different field, is a conflict")
    func typingInAFieldOfAnAgentDuringASave() async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        let theirs = original + "\nTheirs\n"
        var flush: Task<String, Never>?
        try await held.whileBusy {
            model.edit(key) { $0.title = "Mine" }
            flush = await startFlush(model)
            board.write(path, theirs)
            for text in ["My", "My text\n"] { model.edit(key) { $0.description = text } }
        }
        _ = await flush?.value
        await model.flush()

        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [.description])
        #expect(conflict.mine.description == "My text\n")
        #expect(conflict.mineText.contains("My text\n"))
        #expect(conflict.theirs.description == "Theirs\n")
        #expect(model.tasks[key]?.title == "Mine")
        #expect(model.tasks[key]?.description == "Theirs\n")
        #expect(model.saveError == nil)
        #expect(board.read(path) == theirs.replacingOccurrences(of: "Task t1", with: "Mine"))
    }

    @Test("T04-42 T04-43 A broken file does not stop the saves of other Tasks, and the error stays until it is saved",
          arguments: ["t1", "t2", "t3"])
    func brokenFileDoesNotStopOtherTasks(_ broken: String) async throws {
        let model = try await makeModel(board)
        let file = "home/\(broken).md"
        let repaired = board.read(file)
        board.write(file, "broken")
        for round in 1...3 {
            for id in ["t1", "t2", "t3"] {
                model.edit(TaskKey(project: "home", id: id)) { $0.title = "Round \(round)" }
            }
            await model.flush()
            #expect(model.saveError != nil)
            #expect(model.tasks[TaskKey(project: "home", id: broken)]?.title == "Round \(round)")
            #expect(board.read(file) == "broken")
            for id in ["t1", "t2", "t3"] where id != broken {
                #expect(board.read("home/\(id).md").contains("title: Round \(round)\n"))
            }
        }

        board.write(file, repaired)
        await model.flush()
        #expect(model.saveError == nil)
        #expect(board.read(file).contains("title: Round 3\n"))
    }

    @Test("T04-43 The error of one Task stays while the edit of another Task is saved by itself")
    func errorStaysDuringOtherSaves() async throws {
        let model = try await makeModel(board, saveDelay: .zero)
        board.write(path, "broken")
        model.edit(key) { $0.title = "Mine" }
        try await wait { model.saveError != nil }

        var errorStays = true
        for round in 1...5 {
            model.edit(TaskKey(project: "home", id: "t2")) { $0.title = "Round \(round)" }
            try await wait {
                errorStays = errorStays && model.saveError != nil
                return board.read("home/t2.md").contains("title: Round \(round)\n")
            }
        }
        await model.flush()
        #expect(errorStays)
        #expect(model.saveError != nil)
        #expect(model.tasks[key]?.title == "Mine")
        #expect(board.read(path) == "broken")
    }

    private func longestWait(
        typing model: BoardModel, for time: Duration, typed: inout [ContinuousClock.Instant]
    ) async throws -> Duration {
        let end = ContinuousClock.now + time
        var longest = Duration.zero
        while .now < end {
            typed.append(.now)
            model.edit(key) { $0.title = "Text \(typed.count)" }
            let now = ContinuousClock.now
            let title = board.read(path).split(separator: "\n").first { $0.hasPrefix("title: ") }
            let saved = title.flatMap { Int($0.dropFirst("title: Text ".count)) } ?? 0
            if saved < typed.count { longest = max(longest, now - typed[saved]) }
            try await Task.sleep(for: .milliseconds(5))
        }
        return longest
    }

    @Test("T04-44 While the person types without a pause, no letter waits more than one second for its save")
    func typingWithoutAPauseIsSaved() async throws {
        _ = try await makeModel(board)
        let model = BoardModel(disk: BoardDisk(root: board.root))
        await model.start()
        var typed: [ContinuousClock.Instant] = []
        var shortest = Duration.seconds(60)
        for _ in 1...6 where shortest >= .seconds(1) {
            shortest = min(shortest, try await longestWait(typing: model, for: .seconds(2), typed: &typed))
        }
        #expect(shortest < .seconds(1))
        await model.flush()
        #expect(board.read(path).contains("title: Text \(typed.count)\n"))
        #expect(model.saveError == nil)
    }

    @Test("T04-49 A space at the end of the title, an Agent title during its save, and more text are a conflict")
    func typingAfterASpaceDuringASave() async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        let theirs = original.replacingOccurrences(of: "Task t1", with: "Theirs")
        var flush: Task<String, Never>?
        try await held.whileBusy {
            model.edit(key) { $0.title = "Task t1 " }
            flush = await startFlush(model)
            board.write(path, theirs)
            for title in ["Task t1 m", "Task t1 mine"] { model.edit(key) { $0.title = title } }
        }
        _ = await flush?.value
        await model.flush()

        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [.title])
        #expect(conflict.mine.title == "Task t1 mine")
        #expect(conflict.mineText.contains("title: Task t1 mine\n"))
        #expect(conflict.theirs.title == "Theirs")
        #expect(model.tasks[key]?.title == "Theirs")
        #expect(model.saveError == nil)
        #expect(board.read(path) == theirs)
    }

    @Test("T04-50 Two fields in conflict are both reported when the person continues to type in only one of them",
          arguments: [TaskField.title, .description])
    func typingInOneOfTwoConflicts(_ typed: TaskField) async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        let theirs = original.replacingOccurrences(of: "Task t1", with: "Theirs") + "\nTheirs\n"
        var last = try #require(model.tasks[key])
        last.title = typed == .title ? "Mine too" : "Mine"
        last.description = typed == .description ? "My text too\n" : "My text\n"
        var flush: Task<String, Never>?
        try await held.whileBusy {
            model.edit(key) {
                $0.title = "Mine"
                $0.description = "My text\n"
            }
            flush = await startFlush(model)
            board.write(path, theirs)
            model.edit(key) { TaskMerge.copy(typed, from: last, to: &$0) }
        }
        _ = await flush?.value
        await model.flush()

        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [.title, .description])
        #expect(conflict.mine.title == last.title)
        #expect(conflict.mine.description == last.description)
        #expect(conflict.mineText.contains("title: \(last.title)\n"))
        #expect(conflict.mineText.contains(last.description))
        #expect(model.tasks[key]?.title == "Theirs")
        #expect(model.tasks[key]?.description == "Theirs\n")
        #expect(board.read(path) == theirs)
    }

    @Test("T04-51 A second conflict in a different field keeps the first field and its text",
          arguments: [[TaskField.title, .description], [.description, .title]])
    func secondConflictInADifferentField(_ sequence: [TaskField]) async throws {
        let model = try await makeModel(board)
        var mine = try #require(model.tasks[key])
        mine.title = "Mine"
        mine.description = "My text\n"
        for field in sequence {
            model.edit(key) { TaskMerge.copy(field, from: mine, to: &$0) }
            if field == .title {
                try changeOnDisk("title: Task t1", "title: Theirs")
            } else {
                board.write(path, board.read(path) + "\nTheirs\n")
            }
            await model.flush()
            try #require(model.conflicts[key]?.fields.contains(field) == true)
        }

        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [.title, .description])
        #expect(conflict.mine.title == "Mine")
        #expect(conflict.mine.description == "My text\n")
        #expect(conflict.mineText.contains("title: Mine\n"))
        #expect(conflict.mineText.contains("My text\n"))
        #expect(conflict.theirs.title == "Theirs")
        #expect(conflict.theirs.description == "Theirs\n")
        #expect(board.read(path) == original.replacingOccurrences(of: "Task t1", with: "Theirs") + "\nTheirs\n")
    }

    @Test("T04-56 A second conflict in the same field has the last text of the person and the last value on disk")
    func secondConflictInTheSameField() async throws {
        let model = try await makeModel(board)
        model.edit(key) { $0.title = "Mine" }
        try changeOnDisk("title: Task t1", "title: Theirs")
        await model.flush()
        try #require(model.conflicts[key]?.mine.title == "Mine")

        await model.resolve(key, choosing: [.title: .theirs])
        model.edit(key) { $0.title = "Mine too" }
        try changeOnDisk("title: Theirs", "title: Theirs too")
        await model.flush()

        let conflict = try #require(model.conflicts[key])
        #expect(model.conflicts.count == 1)
        #expect(conflict.fields == [.title])
        #expect(conflict.mine.title == "Mine too")
        #expect(conflict.mineText.contains("title: Mine too\n"))
        #expect(conflict.theirs.title == "Theirs too")
        #expect(model.tasks[key]?.title == "Theirs too")
        #expect(model.saveError == nil)
        #expect(!model.hasUnsavedEdits)
        #expect(board.read(path) == original.replacingOccurrences(of: "Task t1", with: "Theirs too"))
    }

    @Test("T04-52 There are unsaved edits after an edit and after a failed save, but not after the start or a good save")
    func unsavedEdits() async throws {
        let model = try await makeModel(board)
        #expect(!model.hasUnsavedEdits)
        model.edit(key) { $0.title = "Mine" }
        #expect(model.hasUnsavedEdits)
        await model.flush()
        #expect(!model.hasUnsavedEdits)

        model.edit(key) { $0.title = "Mine too" }
        board.write(path, "broken")
        await model.flush()
        #expect(model.saveError != nil)
        #expect(model.hasUnsavedEdits)

        board.write(path, original)
        await model.flush()
        #expect(!model.hasUnsavedEdits)
    }

    @Test("T04-59 The title from the start of the edit comes back when the last letter goes away during a save")
    func titleIsEmptyDuringASave() async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        var flush: Task<String, Never>?
        try await held.whileBusy {
            model.setTitle("T", for: key, first: "Task t1")
            flush = await startFlush(model)
            model.setTitle("", for: key, first: "Task t1")
            #expect(model.tasks[key]?.title == "Task t1")
        }
        #expect(await flush?.value == original)
        #expect(model.tasks[key]?.title == "Task t1")
        #expect(model.saveError == nil)
        #expect(model.conflicts.isEmpty)
        #expect(!model.hasUnsavedEdits)
    }
}
