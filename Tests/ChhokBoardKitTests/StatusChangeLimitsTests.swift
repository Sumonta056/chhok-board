@testable import ChhokBoardKit
import Foundation
import Testing

private enum Moment: CaseIterable, Sendable { case before, during, after }

@MainActor
@Suite(.mainActorLimit, .timeLimit(.minutes(5))) struct StatusChangeLimitsTests {
    private let board = TemporaryBoard()
    private let key = TaskKey(project: "home", id: "t1")
    private let ids = ["t1", "t2", "t3"]

    private func text(_ status: String?, title: String = "Task t1", extra: String = "") -> String {
        "---\ntitle: \(title)\n\(status.map { "status: \($0)\n" } ?? "")order: 1000\n\(extra)---\n"
    }

    private let marker = "<<<<<<< HEAD\n"

    private func expectSaved(_ model: BoardModel, _ status: String) {
        #expect(board.read("home/t1.md").contains("status: \(status)\n"))
        #expect(model.tasks[key]?.status == status)
        #expect(!model.hasUnknownStatus(key))
        #expect(model.conflicts.isEmpty)
        #expect(!model.hasUnsavedEdits)
        #expect(model.saveError == nil)
    }

    private func startConflict(mine: String, theirs: String, in model: BoardModel) async throws {
        board.write("home/t1.md", text(theirs))
        model.setStatus(mine, for: key)
        await model.flush()
        let conflict = try #require(model.conflicts[key])
        try #require(conflict.fields == [.status])
        try #require(conflict.mine.status == mine)
        try #require(conflict.theirs.status == theirs)
    }

    @Test("T10-24 The person and an Agent both move a Task to the new name, before, during or after the rename",
          arguments: Moment.allCases)
    fileprivate func bothMoveToTheNewName(_ moment: Moment) async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        board.write("home/t1.md", text("To Do", extra: marker))
        if moment == .before { model.setStatus("In Progress", for: key) }
        if moment == .during {
            var renaming: Task<Void, any Error>?
            try await held.whileBusy {
                renaming = Task { try await model.renameStatus("In Progress", to: "Doing", in: "home") }
                for _ in 0..<50 { await Task.yield() }
                model.setStatus("In Progress", for: key)
            }
            try await #require(renaming).value
        } else {
            try await model.renameStatus("In Progress", to: "Doing", in: "home")
        }
        if moment == .after {
            board.write("home/t1.md", text("To Do"))
            await model.reload()
            model.setStatus("Doing", for: key)
        }
        board.write("home/t1.md", text("Doing"))
        await model.flush()

        expectSaved(model, "Doing")
    }

    @Test("T10-24 A conflict ends when the rename gives the Status of the person the name that the Agent wrote before")
    func agentWritesTheNewNameBeforeTheRename() async throws {
        let model = try await makeModel(board)
        try await startConflict(mine: "In Progress", theirs: "Doing", in: model)
        try await model.renameStatus("In Progress", to: "Doing", in: "home")

        expectSaved(model, "Doing")
    }

    @Test("T10-24 A move of an Agent with the old name in a broken file, and a move of the person after the rename, are the same Status")
    func agentMovesWithTheOldNameInABrokenFile() async throws {
        let model = try await makeModel(board)
        model.openTask = key
        board.write("home/t1.md", text("In Progress", extra: marker))
        await model.reload()
        try await model.renameStatus("In Progress", to: "Doing", in: "home")
        model.setStatus("Doing", for: key)
        board.write("home/t1.md", text("In Progress"))
        await model.flush()

        expectSaved(model, "Doing")
    }

    private func renameWithAnError(_ model: BoardModel) async throws {
        let error = await #expect(throws: (any Error).self) {
            try await model.renameStatus("To Do", to: "Next", in: "home")
        }
        let message = try #require(error).localizedDescription
        #expect(!message.isEmpty && !["ChhokBoardKit", "DiskError"].contains { message.contains($0) })
    }

    private func expectNoTaskIsLost(_ model: BoardModel) {
        #expect(Set(model.tasks.keys.map(\.id)) == Set(ids))
        #expect(Set(model.columns(of: "home").flatMap(\.tasks).map(\.id)) == Set(ids))
        for id in ids { #expect(board.read("home/\(id).md").contains("title: Task \(id)\n")) }
        #expect(model.projects.first?.statuses.map(\.name) == ["To Do", "In Progress", "Done"])
    }

    private func expectRenamed(_ model: BoardModel) {
        #expect(model.projects.first?.statuses.map(\.name) == ["Next", "In Progress", "Done"])
        #expect(model.columns(of: "home").first?.tasks.map(\.id) == ids)
        for id in ids {
            #expect(board.read("home/\(id).md").contains("title: Task \(id)\nstatus: Next\n"))
            #expect(!model.hasUnknownStatus(TaskKey(project: "home", id: id)))
        }
        #expect(model.conflicts.isEmpty)
        #expect(!model.hasUnsavedEdits)
        #expect(model.saveError == nil)
    }

    @Test("T10-25 A rename that stops at a file gives an error and loses no Task, and a second rename completes the work, also after a restart",
          arguments: ["t1", "t2", "t3", "project"], [false, true])
    func renameStopsHalfway(_ file: String, _ isRestarted: Bool) async throws {
        var model = try await makeModel(board)
        board.write("home/project.md",
                    "---\nname: Home\nstatuses:\n  - To Do | blue\n  - In Progress | amber\n  - Done | green | closed\n---\n")
        await model.reload()
        board.setPermissions(0o444, of: "home/\(file).md")
        try await renameWithAnError(model)
        if file == "project" { #expect(ids.allSatisfy { board.read("home/\($0).md").contains("status: Next\n") }) }
        expectNoTaskIsLost(model)

        board.setPermissions(0o644, of: "home/\(file).md")
        if isRestarted {
            model = BoardModel(disk: BoardDisk(root: board.root), saveDelay: .seconds(60), changes: silentWatch)
            await model.start()
            expectNoTaskIsLost(model)
        }
        try await model.renameStatus("To Do", to: "Next", in: "home")
        expectRenamed(model)
    }

    @Test("T10-26 A Task without the key status gets the selected Status in its file after a remove",
          arguments: ["In Progress", "Done"], [false, true])
    func removeWithoutTheKey(_ target: String, _ isBroken: Bool) async throws {
        let model = try await makeModel(board)
        board.write("home/t1.md", text(nil))
        await model.reload()
        try #require(model.tasks[key]?.status == "To Do")
        if isBroken { board.write("home/t1.md", text(nil, extra: marker)) }
        try await model.removeStatus("To Do", movingTasksTo: target, in: "home")
        if isBroken {
            #expect(board.read("home/t1.md") == text(nil, extra: marker))
            board.write("home/t1.md", text(nil))
            await model.reload()
            await model.flush()
        }

        #expect(board.read("home/t1.md").contains("title: Task t1\n"))
        expectSaved(model, target)
    }

    @Test("T10-26 A Task without the key status and with an unsaved title gets the title and the selected Status after a remove",
          arguments: ["In Progress", "Done"])
    func removeWithoutTheKeyAndWithAnEdit(_ target: String) async throws {
        let model = try await makeModel(board)
        board.write("home/t1.md", text(nil))
        await model.reload()
        board.write("home/t1.md", text(nil, extra: marker))
        model.edit(key) { $0.title = "Mine" }
        try await model.removeStatus("To Do", movingTasksTo: target, in: "home")
        board.write("home/t1.md", text(nil))
        await model.flush()

        #expect(board.read("home/t1.md").contains("title: Mine\n"))
        expectSaved(model, target)
    }

    @Test("T10-27 After a rename, a conflict in status shows the new name on the side that has this Status",
          arguments: ["Done", "In Progress"], [["Next"], ["Next", "Later"]])
    func conflictShowsTheNewName(_ renamed: String, _ names: [String]) async throws {
        let model = try await makeModel(board)
        try await startConflict(mine: "Done", theirs: "In Progress", in: model)
        var last = renamed
        for name in names {
            try await model.renameStatus(last, to: name, in: "home")
            last = name
        }

        let conflict = try #require(model.conflicts[key])
        let theirs = renamed == "In Progress" ? last : "In Progress"
        #expect(conflict.fields == [.status])
        #expect(conflict.mine.status == (renamed == "Done" ? last : "Done"))
        #expect(conflict.theirs.status == theirs)
        #expect(model.tasks[key]?.status == theirs)
        #expect(board.read("home/t1.md") == text(theirs))
        #expect(!model.hasUnsavedEdits)
    }

    @Test("T10-34 A move of the person during a rename that stops halfway is saved with no conflict",
          arguments: ["t2", "t3", "project"])
    func moveDuringARenameThatStops(_ file: String) async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        board.setPermissions(0o444, of: "home/\(file).md")
        var renaming: Task<Void, any Error>?
        try await held.whileBusy {
            renaming = Task { try await model.renameStatus("To Do", to: "Next", in: "home") }
            for _ in 0..<50 { await Task.yield() }
            model.setStatus("Done", for: key)
        }
        let work = try #require(renaming)
        await #expect(throws: (any Error).self) { try await work.value }
        await model.flush()
        expectSaved(model, "Done")

        board.setPermissions(0o644, of: "home/\(file).md")
        try await model.renameStatus("To Do", to: "Next", in: "home")
        expectSaved(model, "Done")
        for id in ["t2", "t3"] { #expect(board.read("home/\(id).md").contains("status: Next\n")) }
    }

    @Test("T10-35 After a remove, a conflict in status shows the selected Status, and it ends when both sides are equal",
          arguments: ["In Progress", "Review"], [false, true])
    func removeAStatusOfAConflict(_ removed: String, _ isEqual: Bool) async throws {
        let model = try await makeModel(board)
        try await model.editProject("home") { try $0.addStatus("Review") }
        try await startConflict(mine: "In Progress", theirs: "Review", in: model)
        let other = removed == "Review" ? "In Progress" : "Review"
        let target = isEqual ? other : "To Do"
        try await model.removeStatus(removed, movingTasksTo: target, in: "home")

        let theirs = removed == "Review" ? target : "Review"
        if isEqual {
            expectSaved(model, theirs)
            return
        }
        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [.status])
        #expect(conflict.mine.status == (removed == "Review" ? "In Progress" : target))
        #expect(conflict.theirs.status == theirs)
        #expect(model.tasks[key]?.status == theirs)
        #expect(board.read("home/t1.md") == text(theirs))
        #expect(!model.hasUnsavedEdits)
    }

    @Test("T10-37 A Status without a Task is not empty when a conflict in status uses it on one side",
          arguments: ["In Progress", "Review"])
    func statusOfAConflictIsNotEmpty(_ used: String) async throws {
        let model = try await makeModel(board)
        try await model.editProject("home") { try $0.addStatus("Review") }
        try await startConflict(mine: "In Progress", theirs: "Review", in: model)
        try #require(model.taskCount(of: "In Progress", in: "home") == 0)
        let before = board.items()
        #expect(model.isUsed(used, in: "home"))
        #expect(try await !model.removeStatusIfEmpty(used, in: "home"))

        #expect(model.projects.first?.statuses.map(\.name).contains(used) == true)
        #expect(board.items() == before)
        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [.status])
        #expect(conflict.mine.status == "In Progress")
        #expect(conflict.theirs.status == "Review")
    }

    @Test("T10-35 A conflict in the title stays when the conflict in status ends", arguments: [false, true])
    func otherFieldStaysInConflict(_ isRename: Bool) async throws {
        let model = try await makeModel(board)
        let theirs = isRename ? "Doing" : "Done"
        board.write("home/t1.md", text(theirs, title: "Theirs"))
        model.edit(key) { $0.title = "Mine" }
        model.setStatus("In Progress", for: key)
        await model.flush()
        try #require(model.conflicts[key]?.fields == [.title, .status])
        if isRename {
            try await model.renameStatus("In Progress", to: "Doing", in: "home")
        } else {
            try await model.removeStatus("In Progress", movingTasksTo: "Done", in: "home")
        }

        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [.title])
        #expect(conflict.mine.title == "Mine")
        #expect(conflict.theirs.title == "Theirs")
        #expect(board.read("home/t1.md") == text(theirs, title: "Theirs"))
        #expect(!model.hasUnsavedEdits)
    }
}
