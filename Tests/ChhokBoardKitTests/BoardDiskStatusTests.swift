@testable import ChhokBoardKit
import Foundation
import Synchronization
import Testing

private let projectText = """
---
# My board
name: Home
icon: home
repository: ~/Projects/home
owner: me # the person
statuses:
  - To Do | blue
  - In Progress | amber
  - Done | green | closed
links:
  - one
---

Notes of the person

"""

private func taskText(_ title: String, _ status: String) -> String {
    """
    ---
    title: \(title)
    status: \(status)
    order: 1000
    # A comment of the Agent
    owner: codex
    ---

    status: To Do

    """
}

private let brokenTexts = [
    "---\nstatus: To Do\n---\n",
    "---\ntitle: Broken\nstatus: To Do\n",
    "---\ntitle: Broken\nstatus: To Do\n<<<<<<< HEAD\n---\n",
    "---\ntitle: Broken\nstatus: To Do\ndue: tomorrow\n---\n",
]

private let agentProjectText = projectText
    .replacingOccurrences(of: "name: Home", with: "name: Name of the Agent")
    .replacingOccurrences(of: "  - Done |", with: "  - Review | teal\n  - Done |")

private struct DiskChange: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let status: String
    let result: @Sendable (String) -> String
    let run: @Sendable (BoardDisk) async throws -> Void
}

private let diskChanges = [
    DiskChange(
        testDescription: "rename", status: "Next",
        result: { $0.replacingOccurrences(of: "- To Do |", with: "- Next |") },
        run: { try await $0.renameStatus("To Do", to: "Next", in: "home") }
    ),
    DiskChange(
        testDescription: "remove", status: "Done",
        result: { $0.replacingOccurrences(of: "  - To Do | blue\n", with: "") },
        run: { try await $0.removeStatus("To Do", movingTasksTo: "Done", in: "home") }
    ),
]

private final class QuickAgent: Sendable {
    private let folder: URL
    private let text: String
    private let start: timespec
    private let isStopped = Mutex(false)
    private let queue = DispatchQueue(label: "Agent", qos: .userInteractive)

    init(folder: URL, text: String) {
        self.folder = folder
        self.text = text
        start = Self.changeTime(of: folder)
    }

    func stop() {
        isStopped.withLock { $0 = true }
    }

    func writesBeforeTheLastTask() async -> Bool {
        await withCheckedContinuation { done in
            queue.async { done.resume(returning: self.writeAfterTheFirstChange()) }
        }
    }

    private func writeAfterTheFirstChange() -> Bool {
        while true {
            let isLast = isStopped.withLock { $0 }
            let now = Self.changeTime(of: folder)
            if now.tv_sec != start.tv_sec || now.tv_nsec != start.tv_nsec { break }
            if isLast { return false }
        }
        do {
            try Data(text.utf8).write(to: folder.appending(path: "project.md"), options: .atomic)
            return try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { name in
                name.hasPrefix("t") && (try? String(contentsOf: folder.appending(path: name), encoding: .utf8))?
                    .contains("status: To Do\norder") == true
            }
        } catch {
            return false
        }
    }

    private static func changeTime(of folder: URL) -> timespec {
        var info = stat()
        stat(folder.path, &info)
        return info.st_mtimespec
    }
}

@Suite struct BoardDiskStatusTests {
    private let board = TemporaryBoard()

    private var disk: BoardDisk { BoardDisk(root: board.root) }

    private func open() async throws -> BoardProject {
        board.write("home/project.md", projectText)
        board.write("home/a1.md", taskText("One", "To Do"))
        board.write("home/b2.md", taskText("Two", "To Do"))
        board.write("home/c3.md", taskText("Three", "In Progress"))
        board.write("home/d4.md", taskText("Four", "Done"))
        board.write("home/attachments/a1/note.md", taskText("Attachment", "To Do"))
        board.write("work/project.md", "---\nname: Work\n---\n")
        board.write("work/a1.md", taskText("Other", "To Do"))
        return try await loadProject()
    }

    private func loadProject() async throws -> BoardProject {
        try #require(try await disk.load().projects.first { $0.id == "home" })
    }

    private func loadStatuses() async throws -> [String: String] {
        let tasks = try await disk.load().tasks.filter { $0.key.project == "home" }
        return Dictionary(uniqueKeysWithValues: tasks.map { ($0.key.id, $0.value.status) })
    }

    private func changedFiles(since before: [String: TemporaryBoard.Item]) -> [String] {
        let after = board.items()
        return Set(before.keys).union(after.keys)
            .filter { before[$0] != after[$0] }
            .filter { (after[$0] ?? before[$0])?.type != .typeDirectory }
            .sorted()
    }

    private func isReadable(_ error: any Error) -> Bool {
        let message = error.localizedDescription
        return !message.isEmpty && !["ChhokBoardKit", "DiskError", "FormatError"].contains { message.contains($0) }
    }

    @Test("T09-01 T09-07 Status changes reach the Tasks")
    func statusChangesReachTheTasks() async throws {
        let project = try await disk.createProject(named: "Home", icon: "home", repository: nil)
        let task = try await disk.createTask(titled: "One", status: "To Do", order: nil, in: project.id)
        try await disk.renameStatus("To Do", to: "Next", in: project.id)
        #expect(try await disk.load().tasks[TaskKey(project: "home", id: task.id)]?.status == "Next")
        try await disk.removeStatus("Next", movingTasksTo: "In Progress", in: project.id)
        let snapshot = try await disk.load()
        #expect(snapshot.tasks[TaskKey(project: "home", id: task.id)]?.status == "In Progress")
        #expect(snapshot.projects[0].statuses.map(\.name) == ["In Progress", "Done"])
    }

    @Test("T09-01 A rename changes only the Status line of its Tasks and of the Project", arguments: ["\n", "\r\n"])
    func renameChangesOnlyTheStatus(_ lineEnd: String) async throws {
        _ = try await open()
        let text = taskText("One", "To Do").replacingOccurrences(of: "\n", with: lineEnd)
        board.write("home/a1.md", text)
        let before = board.items()
        try await disk.renameStatus("To Do", to: "Next", in: "home")
        #expect(changedFiles(since: before) == ["home/a1.md", "home/b2.md", "home/project.md"])
        #expect(board.read("home/a1.md") == text.replacingOccurrences(of: "\(lineEnd)status: To Do\(lineEnd)order", with: "\(lineEnd)status: Next\(lineEnd)order"))
        #expect(board.read("home/b2.md") == taskText("Two", "Next"))
        #expect(board.read("home/project.md") == projectText.replacingOccurrences(of: "- To Do |", with: "- Next |"))
    }

    @Test("T09-01 All Tasks have the exact name that the Project has", arguments: [
        ("  Next ", "Next"), ("[x] Odd: name #1", "[x] Odd: name #1"), ("ছক", "ছক"), ("\"Quoted\"", "\"Quoted\""),
        ("true", "true"), ("- Later", "- Later"),
    ])
    func renameWritesTheSameNameEverywhere(_ name: String, _ expected: String) async throws {
        _ = try await open()
        try await disk.renameStatus("To Do", to: name, in: "home")
        #expect(try await loadProject().statuses.map(\.name) == [expected, "In Progress", "Done"])
        #expect(try await loadStatuses() == ["a1": expected, "b2": expected, "c3": "In Progress", "d4": "Done"])
        #expect(try await disk.load().problems == [])
    }

    @Test("T09-01 A Task without a Status follows the new name of the first Status")
    func renameWithATaskWithoutAStatus() async throws {
        _ = try await open()
        board.write("home/e5.md", "---\ntitle: Five\n---\n")
        try await disk.renameStatus("To Do", to: "Next", in: "home")
        #expect(try await loadStatuses()["e5"] == "Next")
    }

    @Test("T09-01 A Task with an unknown Status and an Agent file do not change")
    func renameLeavesOtherFiles() async throws {
        _ = try await open()
        board.write("home/e5.md", taskText("Five", "Waiting"))
        board.write("home/f6.md", taskText("Six", "to do"))
        board.write("home/AGENTS.md", taskText("Guide", "To Do"))
        board.write("home/CLAUDE.md", taskText("Guide", "To Do"))
        let before = board.items()
        try await disk.renameStatus("To Do", to: "Next", in: "home")
        #expect(changedFiles(since: before) == ["home/a1.md", "home/b2.md", "home/project.md"])
    }

    @Test("T09-02 A rename can change only the case", arguments: ["to do", "TO DO"])
    func renameOnlyTheCase(_ name: String) async throws {
        _ = try await open()
        try await disk.renameStatus("To Do", to: name, in: "home")
        #expect(try await loadProject().statuses.map(\.name) == [name, "In Progress", "Done"])
        #expect(try await loadStatuses() == ["a1": name, "b2": name, "c3": "In Progress", "d4": "Done"])
    }

    @Test("T09-03 A name that exists is an error, and no file changes", arguments: ["Done", "done", " DONE ", "In Progress"])
    func renameToAnExistingName(_ name: String) async throws {
        _ = try await open()
        let before = board.items()
        await #expect(throws: StatusError.duplicateName) {
            try await disk.renameStatus("To Do", to: name, in: "home")
        }
        #expect(board.items() == before)
    }

    @Test("T09-03 A name that is empty or has a wrong character is an error, and no file changes", arguments: [
        ("", .emptyName), (" \t", .emptyName), ("A | B", .badCharacter), ("A\nB", .badCharacter),
    ] as [(String, StatusError)])
    func renameToAWrongName(_ name: String, _ error: StatusError) async throws {
        _ = try await open()
        let before = board.items()
        await #expect(throws: error) { try await disk.renameStatus("To Do", to: name, in: "home") }
        #expect(board.items() == before)
    }

    @Test("T09-05 The same rename finishes the work after a stop", arguments: [["a1"], ["b2"], ["a1", "b2"]])
    func renameAfterAStop(_ finished: [String]) async throws {
        _ = try await open()
        for id in finished {
            let text = board.read("home/\(id).md")
            board.write("home/\(id).md", text.replacingOccurrences(of: "status: To Do\norder", with: "status: Next\norder"))
        }
        try await disk.renameStatus("To Do", to: "Next", in: "home")
        #expect(board.read("home/a1.md") == taskText("One", "Next"))
        #expect(board.read("home/b2.md") == taskText("Two", "Next"))
        #expect(board.read("home/project.md") == projectText.replacingOccurrences(of: "- To Do |", with: "- Next |"))
        #expect(try await loadStatuses() == ["a1": "Next", "b2": "Next", "c3": "In Progress", "d4": "Done"])
    }

    @Test("T09-05 A rename that stops at a read-only Task keeps the old Project file, and the same rename finishes",
          arguments: ["a1", "b2"])
    func renameStopsAtAReadOnlyTask(_ id: String) async throws {
        _ = try await open()
        board.setPermissions(0o444, of: "home/\(id).md")
        let error = await #expect(throws: (any Error).self) {
            try await disk.renameStatus("To Do", to: "Next", in: "home")
        }
        #expect(isReadable(try #require(error)))
        #expect(board.read("home/project.md") == projectText)

        board.setPermissions(0o644, of: "home/\(id).md")
        try await disk.renameStatus("To Do", to: "Next", in: "home")
        #expect(try await loadStatuses() == ["a1": "Next", "b2": "Next", "c3": "In Progress", "d4": "Done"])
        #expect(try await loadProject().statuses.map(\.name) == ["Next", "In Progress", "Done"])
    }

    @Test("T09-06 A broken Task file does not stop a rename and stays a visible problem", arguments: brokenTexts)
    func renameWithABrokenFile(_ text: String) async throws {
        _ = try await open()
        board.write("home/a0.md", text)
        try await disk.renameStatus("To Do", to: "Next", in: "home")
        #expect(board.read("home/a0.md") == text)
        #expect(try await loadStatuses() == ["a1": "Next", "b2": "Next", "c3": "In Progress", "d4": "Done"])
        #expect(try await loadProject().statuses.map(\.name) == ["Next", "In Progress", "Done"])
        #expect(try await disk.load().problems.map(\.path) == ["home/a0.md"])
    }

    @Test("T09-07 The Tasks of a removed Status move to the selected Status", arguments: ["In Progress", "Done"])
    func removeMovesTheTasks(_ other: String) async throws {
        _ = try await open()
        let before = board.items()
        try await disk.removeStatus("To Do", movingTasksTo: other, in: "home")
        #expect(changedFiles(since: before) == ["home/a1.md", "home/b2.md", "home/project.md"])
        #expect(board.read("home/a1.md") == taskText("One", other))
        #expect(board.read("home/b2.md") == taskText("Two", other))
        #expect(board.read("home/project.md") == projectText.replacingOccurrences(of: "  - To Do | blue\n", with: ""))
    }

    @Test("T09-07 A Task without a Status moves with the first Status to the selected Status")
    func removeMovesATaskWithoutAStatus() async throws {
        _ = try await open()
        board.write("home/e5.md", "---\ntitle: Five\n---\n")
        try await disk.removeStatus("To Do", movingTasksTo: "Done", in: "home")
        #expect(try await loadStatuses() == ["a1": "Done", "b2": "Done", "c3": "In Progress", "d4": "Done", "e5": "Done"])
    }

    @Test("T09-07 A selected Status that does not exist or is removed is an error, and no file changes",
          arguments: ["Gone", "To Do", "in progress", ""])
    func removeToAWrongStatus(_ other: String) async throws {
        _ = try await open()
        let before = board.items()
        let error = await #expect(throws: (any Error).self) {
            try await disk.removeStatus("To Do", movingTasksTo: other, in: "home")
        }
        #expect(isReadable(try #require(error)))
        #expect(board.items() == before)
    }

    @Test("T09-08 The remove of a Status without Tasks changes only the Project file")
    func removeWithoutTasks() async throws {
        _ = try await open()
        try FileManager.default.removeItem(at: board.root.appending(path: "home/c3.md"))
        let before = board.items()
        try await disk.removeStatus("In Progress", movingTasksTo: "To Do", in: "home")
        #expect(changedFiles(since: before) == ["home/project.md"])
        #expect(board.read("home/project.md") == projectText.replacingOccurrences(of: "  - In Progress | amber\n", with: ""))
    }

    @Test("T09-09 The remove of the last closed Status is an error, and its Tasks do not move")
    func removeTheLastClosedStatus() async throws {
        _ = try await open()
        let before = board.items()
        await #expect(throws: StatusError.lastClosed) {
            try await disk.removeStatus("Done", movingTasksTo: "To Do", in: "home")
        }
        #expect(board.items() == before)
    }

    @Test("T09-09 The remove of the last open Status is an error, and its Tasks do not move")
    func removeTheLastOpenStatus() async throws {
        _ = try await open()
        try await disk.removeStatus("In Progress", movingTasksTo: "To Do", in: "home")
        let before = board.items()
        await #expect(throws: StatusError.lastOpen) {
            try await disk.removeStatus("To Do", movingTasksTo: "Done", in: "home")
        }
        #expect(board.items() == before)
    }

    @Test("T09-09 The last closed Status cannot open, and the file keeps it closed")
    func reopenTheLastClosedStatus() async throws {
        var project = try await open()
        let before = board.items()
        #expect(throws: StatusError.lastClosed) { try project.setClosed(false, for: "Done") }
        try await disk.save(project)
        #expect(board.items() == before)
    }

    @Test("T09-10 A new order of the Statuses is on disk, and no Task file changes")
    func reorderStatuses() async throws {
        var project = try await open()
        let before = board.items()
        project.moveStatus(from: 0, to: 2)
        try await disk.save(project)
        #expect(changedFiles(since: before) == ["home/project.md"])
        #expect(board.read("home/project.md") == projectText.replacingOccurrences(
            of: "  - To Do | blue\n  - In Progress | amber\n  - Done | green | closed\n",
            with: "  - In Progress | amber\n  - Done | green | closed\n  - To Do | blue\n"
        ))
        #expect(try await loadProject() == project)
        #expect(try await loadStatuses() == ["a1": "To Do", "b2": "To Do", "c3": "In Progress", "d4": "Done"])
    }

    @Test("T09-11 Six Statuses on disk have six colors, and the seventh repeats one")
    func colorsOfNewStatuses() async throws {
        var project = try await open()
        for name in ["Four", "Five", "Six"] {
            try project.addStatus(name)
            try await disk.save(project)
            project = try await loadProject()
        }
        #expect(project.statuses.count == 6)
        #expect(Set(project.statuses.map(\.color)).count == 6)

        try project.addStatus("Seven")
        try await disk.save(project)
        let saved = try await loadProject()
        #expect(saved == project)
        #expect(saved.statuses.count == 7)
        #expect(Set(saved.statuses.map(\.color)).count == 6)
    }

    @Test("T09-12 A new Project name changes one line, and the folder name stays")
    func renameTheProject() async throws {
        var project = try await open()
        let before = board.items()
        project.name = "New house"
        try await disk.save(project)
        #expect(changedFiles(since: before) == ["home/project.md"])
        #expect(board.names(in: "") == ["home", "work"])
        #expect(board.read("home/project.md") == projectText.replacingOccurrences(of: "name: Home", with: "name: New house"))
        #expect(try await loadProject() == project)
    }

    @Test("T09-12 An empty Project name is an error, and no file changes", arguments: ["", "  ", "\n"])
    func emptyProjectName(_ name: String) async throws {
        var project = try await open()
        let before = board.items()
        project.name = name
        let changed = project
        let error = await #expect(throws: (any Error).self) { try await disk.save(changed) }
        #expect(isReadable(try #require(error)))
        #expect(board.items() == before)
    }

    @Test("T09-13 The key of a removed Linked Repository goes away")
    func removeTheRepository() async throws {
        var project = try await open()
        project.repository = nil
        try await disk.save(project)
        #expect(board.read("home/project.md") == projectText.replacingOccurrences(of: "repository: ~/Projects/home\n", with: ""))
        #expect(try await loadProject().repository == nil)
    }

    @Test("T09-14 Unknown keys, comments and the text below the header stay after each change")
    func unknownKeysStay() async throws {
        var project = try await open()
        project.name = "House"
        project.icon = "server"
        project.repository = "~/Projects/house"
        project.setColor(.pink, for: "To Do")
        try project.setClosed(true, for: "In Progress")
        try await disk.save(project)
        try await disk.renameStatus("To Do", to: "Next", in: "home")
        try await disk.removeStatus("In Progress", movingTasksTo: "Next", in: "home")
        #expect(board.read("home/project.md") == projectText
            .replacingOccurrences(of: "name: Home", with: "name: House")
            .replacingOccurrences(of: "icon: home", with: "icon: server")
            .replacingOccurrences(of: "~/Projects/home", with: "~/Projects/house")
            .replacingOccurrences(of: "  - To Do | blue\n  - In Progress | amber\n", with: "  - Next | pink\n"))
    }

    @Test("T09-19 A save or a rename without a change writes no file")
    func noChangeWritesNothing() async throws {
        let project = try await open()
        let before = board.items()
        try await disk.save(project)
        try await disk.renameStatus("To Do", to: "To Do", in: "home")
        #expect(board.items() == before)
    }

    @Test("T09-20 A rename or a remove of a Status that the Project does not have changes no file")
    func unknownStatusChangesNothing() async throws {
        _ = try await open()
        board.write("home/e5.md", taskText("Five", "Waiting"))
        let before = board.items()
        _ = try? await disk.renameStatus("Waiting", to: "Next", in: "home")
        _ = try? await disk.removeStatus("Waiting", movingTasksTo: "To Do", in: "home")
        #expect(board.items() == before)
    }

    @Test("T09-21 A remove that stops at a read-only Task keeps the Status, and the same remove finishes",
          arguments: ["a1", "b2"])
    func removeStopsAtAReadOnlyTask(_ id: String) async throws {
        _ = try await open()
        board.setPermissions(0o444, of: "home/\(id).md")
        let error = await #expect(throws: (any Error).self) {
            try await disk.removeStatus("To Do", movingTasksTo: "In Progress", in: "home")
        }
        #expect(isReadable(try #require(error)))
        #expect(board.read("home/project.md") == projectText)

        board.setPermissions(0o644, of: "home/\(id).md")
        try await disk.removeStatus("To Do", movingTasksTo: "In Progress", in: "home")
        #expect(try await loadStatuses() == ["a1": "In Progress", "b2": "In Progress", "c3": "In Progress", "d4": "Done"])
        #expect(try await loadProject().statuses.map(\.name) == ["In Progress", "Done"])
    }

    @Test("T09-22 A broken Task file does not stop a remove and stays a visible problem", arguments: brokenTexts)
    func removeWithABrokenFile(_ text: String) async throws {
        _ = try await open()
        board.write("home/a0.md", text)
        try await disk.removeStatus("To Do", movingTasksTo: "In Progress", in: "home")
        #expect(board.read("home/a0.md") == text)
        #expect(try await loadStatuses() == ["a1": "In Progress", "b2": "In Progress", "c3": "In Progress", "d4": "Done"])
        #expect(try await disk.load().problems.map(\.path) == ["home/a0.md"])
    }

    @Test("T09-23 A broken Project file is not written over, and no Task changes")
    func brokenProjectFile() async throws {
        var project = try await open()
        project.name = "House"
        let changed = project
        board.write("home/project.md", "---\nname: Home\n<<<<<<< HEAD\n---\n")
        let before = board.items()
        await #expect(throws: FormatError.badLine(3)) { try await disk.save(changed) }
        await #expect(throws: FormatError.badLine(3)) { try await disk.renameStatus("To Do", to: "Next", in: "home") }
        await #expect(throws: FormatError.badLine(3)) {
            try await disk.removeStatus("To Do", movingTasksTo: "Done", in: "home")
        }
        #expect(board.items() == before)
    }

    @Test("T09-24 A Project folder that does not exist is an error and is not made")
    func unknownProject() async throws {
        _ = try await open()
        let before = board.items()
        await #expect(throws: (any Error).self) { try await disk.save(BoardProject(id: "gone", name: "Gone")) }
        await #expect(throws: (any Error).self) { try await disk.renameStatus("To Do", to: "Next", in: "gone") }
        await #expect(throws: (any Error).self) {
            try await disk.removeStatus("To Do", movingTasksTo: "Done", in: "gone")
        }
        #expect(board.items() == before)
    }

    @Test("T09-19 A long path that a person wrote in the Project file stays when a different field changes")
    func longPathStays() async throws {
        _ = try await open()
        let text = projectText.replacingOccurrences(of: "~/Projects/home", with: "\(NSHomeDirectory())/Projects/home")
        board.write("home/project.md", text)
        var project = try await loadProject()
        let before = board.items()
        try await disk.save(project)
        #expect(board.items() == before)

        project.name = "House"
        try await disk.save(project)
        #expect(board.read("home/project.md") == text.replacingOccurrences(of: "name: Home", with: "name: House"))
    }

    @Test("T09-25 A rename that stops at a read-only Project file is an error, and the same rename finishes")
    func renameStopsAtAReadOnlyProjectFile() async throws {
        _ = try await open()
        board.setPermissions(0o444, of: "home/project.md")
        let error = await #expect(throws: (any Error).self) {
            try await disk.renameStatus("To Do", to: "Next", in: "home")
        }
        #expect(isReadable(try #require(error)))
        #expect(board.read("home/project.md") == projectText)

        board.setPermissions(0o644, of: "home/project.md")
        try await disk.renameStatus("To Do", to: "Next", in: "home")
        #expect(board.read("home/a1.md") == taskText("One", "Next"))
        #expect(board.read("home/b2.md") == taskText("Two", "Next"))
        #expect(board.read("home/c3.md") == taskText("Three", "In Progress"))
        #expect(board.read("home/project.md") == projectText.replacingOccurrences(of: "- To Do |", with: "- Next |"))
    }

    @Test("T09-26 A new Linked Repository in the home folder has the short form", arguments: [
        ("\(NSHomeDirectory())/Projects/new", "~/Projects/new"),
        ("\(NSHomeDirectory())/Projects/new/", "~/Projects/new"),
        ("~/Projects/new", "~/Projects/new"),
        ("/opt/new", "/opt/new"),
    ])
    func newRepositoryHasTheShortForm(_ path: String, _ expected: String) async throws {
        var project = try await open()
        project.repository = path
        try await disk.save(project)
        #expect(board.read("home/project.md") == projectText.replacingOccurrences(of: "~/Projects/home", with: expected))
        #expect(try await loadProject().repository == expected)
        let created = try await disk.createProject(named: "New", icon: "home", repository: path)
        #expect(created.repository == expected)
    }

    @Test("T09-27 A Task without a Status shows in the new first Status, and its file does not change")
    func reorderWithATaskWithoutAStatus() async throws {
        var project = try await open()
        board.write("home/e5.md", "---\ntitle: Five\n---\n")
        #expect(try await loadStatuses()["e5"] == "To Do")
        let before = board.items()
        project.moveStatus(from: 0, to: 1)
        try await disk.save(project)
        #expect(changedFiles(since: before) == ["home/project.md"])
        #expect(try await loadStatuses()["e5"] == "In Progress")
    }

    @Test("T09-29 Each Status error is one clear sentence", arguments: [
        (.emptyName, "name"), (.duplicateName, "name"), (.badCharacter, "|"), (.lastOpen, "open"), (.lastClosed, "closed"),
    ] as [(StatusError, String)])
    func statusErrorIsASentence(_ error: StatusError, _ word: String) {
        let text = error.localizedDescription
        #expect(isReadable(error))
        #expect(!text.contains("StatusError"))
        #expect(text.contains(word))
        #expect(text.first?.isUppercase == true)
        #expect(text.hasSuffix("."))
        #expect(!text.dropLast().contains(". "))
        #expect(text == text.singleLine)
    }

    @Test("T09-29 Each Status error has its own sentence")
    func statusErrorsAreDifferent() {
        let errors: [StatusError] = [.emptyName, .duplicateName, .badCharacter, .lastOpen, .lastClosed]
        #expect(Set(errors.map(\.localizedDescription)).count == errors.count)
    }

    private func changeWhileAnAgentWrites(_ text: String, _ change: DiskChange) async throws -> (any Error)? {
        var last: (any Error)?
        for _ in 1...5 {
            board.write("home/project.md", projectText)
            for number in 1000..<1300 { board.write("home/t\(number).md", taskText("Task", "To Do")) }
            let agent = QuickAgent(folder: board.root.appending(path: "home"), text: text)
            async let isInTime = agent.writesBeforeTheLastTask()
            last = nil
            do { try await change.run(disk) } catch { last = error }
            agent.stop()
            if await isInTime { return last }
        }
        try #require(Bool(false), "The Agent did not write before the last Task file in 5 tries. Last error: \(String(describing: last))")
        return last
    }

    @Test("T09-44 The changes of an Agent during a rename or a remove stay in the Project file", arguments: diskChanges)
    fileprivate func agentChangesTheProjectDuringTheChange(_ change: DiskChange) async throws {
        let error = try await changeWhileAnAgentWrites(agentProjectText, change)
        #expect(error == nil)
        #expect(board.read("home/project.md") == change.result(agentProjectText))
        let snapshot = try await disk.load()
        #expect(snapshot.tasks.count == 300)
        #expect(Set(snapshot.tasks.values.map(\.status)) == [change.status])
    }

    @Test("T09-44 When an Agent removes or renames the Status during the change, there is an error, and its Project file stays",
          arguments: diskChanges, [
              agentProjectText.replacingOccurrences(of: "  - To Do | blue\n", with: ""),
              agentProjectText.replacingOccurrences(of: "- To Do |", with: "- Ideas |"),
          ])
    fileprivate func agentTakesTheStatusAway(_ change: DiskChange, _ text: String) async throws {
        let error = try await changeWhileAnAgentWrites(text, change)
        #expect(isReadable(try #require(error)))
        #expect(board.read("home/project.md") == text)
    }

    @Test("T09-43 An empty Status is removed, and only the Project file changes")
    func removeAnEmptyStatus() async throws {
        _ = try await open()
        try FileManager.default.removeItem(at: board.root.appending(path: "home/c3.md"))
        board.write("home/a0.md", "---\ntitle: Broken\nstatus: In Progress\ndue: tomorrow\n---\n")
        board.write("home/e5.md", taskText("Five", "in progress"))
        board.write("home/f6.md", "---\ntitle: Six\n---\n")
        board.write("home/AGENTS.md", taskText("Guide", "In Progress"))
        board.write("work/c3.md", taskText("Other", "In Progress"))
        let before = board.items()
        #expect(try await disk.removeStatusIfEmpty("In Progress", in: "home"))
        #expect(changedFiles(since: before) == ["home/project.md"])
        #expect(board.read("home/project.md") == projectText.replacingOccurrences(of: "  - In Progress | amber\n", with: ""))
    }

    @Test("T09-43 A Status with a Task on disk stays, and no file changes", arguments: ["To Do", "In Progress"])
    func statusWithATaskStays(_ name: String) async throws {
        _ = try await open()
        let before = board.items()
        #expect(try await !disk.removeStatusIfEmpty(name, in: "home"))
        #expect(board.items() == before)
    }

    @Test("T09-43 The first Status with only a Task without a Status stays, and no file changes")
    func firstStatusWithATaskWithoutAStatusStays() async throws {
        board.write("home/project.md", projectText)
        board.write("home/e5.md", "---\ntitle: Five\n---\n")
        let before = board.items()
        #expect(try await !disk.removeStatusIfEmpty("To Do", in: "home"))
        #expect(board.items() == before)
        #expect(try await disk.removeStatusIfEmpty("In Progress", in: "home"))
    }

    @Test("T09-43 The remove of the last open or closed Status is an error with and without a Task", arguments: [false, true])
    func removeTheLastStatusIfEmpty(_ hasTasks: Bool) async throws {
        board.write("home/project.md", "---\nname: Home\nstatuses:\n  - To Do | blue\n  - Done | green | closed\n---\n")
        if hasTasks {
            board.write("home/a1.md", taskText("One", "To Do"))
            board.write("home/d4.md", taskText("Four", "Done"))
        }
        let before = board.items()
        await #expect(throws: StatusError.lastClosed) { try await disk.removeStatusIfEmpty("Done", in: "home") }
        await #expect(throws: StatusError.lastOpen) { try await disk.removeStatusIfEmpty("To Do", in: "home") }
        #expect(board.items() == before)
    }

    @Test("T09-43 A Status or a Project that does not exist, and a broken Project file, are errors")
    func removeIfEmptyWithAnError() async throws {
        _ = try await open()
        for (name, project) in [("Gone", "home"), ("in progress", "home"), ("To Do", "gone")] {
            let before = board.items()
            let error = await #expect(throws: (any Error).self) {
                try await disk.removeStatusIfEmpty(name, in: project)
            }
            #expect(isReadable(try #require(error)))
            #expect(board.items() == before)
        }
        board.write("home/project.md", "---\nname: Home\n<<<<<<< HEAD\n---\n")
        await #expect(throws: FormatError.badLine(3)) { try await disk.removeStatusIfEmpty("To Do", in: "home") }
    }

    @Test("T09-43 A Task file that cannot be opened is an error, and the Status stays")
    func removeIfEmptyWithAnUnreadableTask() async throws {
        _ = try await open()
        board.setPermissions(0o000, of: "home/c3.md")
        defer { board.setPermissions(0o644, of: "home/c3.md") }
        await #expect(throws: (any Error).self) { try await disk.removeStatusIfEmpty("In Progress", in: "home") }
        #expect(board.read("home/project.md") == projectText)
    }
}
