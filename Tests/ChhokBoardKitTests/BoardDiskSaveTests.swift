@testable import ChhokBoardKit
import Foundation
import Testing

private let example = """
---
id: a1
title: One
status: To Do
priority: high
tags: [Files]
due: 2026-12-25
remind: 09:00
order: 1000
# A comment of the Agent
owner: codex
checklist:
  - "[ ] First"
---

Old text

"""

private let formats = [
    example,
    example.replacingOccurrences(of: "\n", with: "\r\n"),
    "\u{FEFF}" + example,
    "---\ntitle:   'One'   # note\nstatus: \"To Do\"\ntags:\n  - Files\n  - Bug\norder: 1000.0\nremind: 14:30\n---\nText",
    "---\ntitle: One\nstatus: To Do\n---",
]

struct DiskEdit: Sendable, CustomTestStringConvertible {
    let name: String
    let mine: @Sendable (inout BoardTask) -> Void
    let old: String
    let new: String

    var testDescription: String { name }
}

private let edits = [
    DiskEdit(name: "title", mine: { $0.title = "Two" }, old: "title: One", new: "title: Two"),
    DiskEdit(name: "priority", mine: { $0.priority = .low }, old: "priority: high", new: "priority: low"),
    DiskEdit(name: "tags", mine: { $0.tags = ["Files", "Bug"] }, old: "tags: [Files]", new: "tags: [Files, Bug]"),
    DiskEdit(
        name: "due day", mine: { $0.due?.day = Day("2026-12-31")! }, old: "due: 2026-12-25", new: "due: 2026-12-31"
    ),
    DiskEdit(name: "reminder", mine: { $0.due?.remind = ClockTime("17:30")! }, old: "remind: 09:00", new: "remind: 17:30"),
    DiskEdit(name: "order", mine: { $0.order = 1500 }, old: "order: 1000", new: "order: 1500"),
    DiskEdit(name: "checklist", mine: { $0.checklist[0].done = true }, old: "[ ] First", new: "[x] First"),
    DiskEdit(name: "description", mine: { $0.description = "New text\n" }, old: "Old text", new: "New text"),
]

@Suite struct BoardDiskSaveTests {
    private let board = TemporaryBoard()
    private let path = "home/a1.md"

    private var disk: BoardDisk { BoardDisk(root: board.root) }

    private func open(_ text: String = example) async throws -> BoardTask {
        board.write("home/project.md", "---\nname: Home\n---\n")
        board.write("home/b2.md", "---\ntitle: Other\nstatus: Done\n---\n")
        board.write(path, text)
        board.setPermissions(0o755, of: "home")
        board.setPermissions(0o644, of: path)
        return try await load()
    }

    private func load() async throws -> BoardTask {
        let snapshot = try await disk.load()
        #expect(snapshot.problems == [])
        return try #require(snapshot.tasks[TaskKey(project: "home", id: "a1")])
    }

    private func changeOnDisk(_ old: String, _ new: String) throws {
        let text = board.read(path)
        try #require(text.contains(old))
        board.write(path, text.replacingOccurrences(of: old, with: new))
    }

    private func removeFile() throws {
        try FileManager.default.removeItem(at: board.root.appending(path: path))
    }

    private func changed(_ task: BoardTask, _ change: (inout BoardTask) -> Void) -> BoardTask {
        var task = task
        change(&task)
        return task
    }

    private func isReadable(_ error: any Error) -> Bool {
        let message = error.localizedDescription
        return !message.isEmpty && !["ChhokBoardKit", "DiskError", "FormatError"].contains { message.contains($0) }
    }

    @Test("T04-01 A field of the person and a Status of an Agent are both in the file", arguments: edits)
    func saveKeepsTheChangeOfAnAgent(_ edit: DiskEdit) async throws {
        let base = try await open()
        try changeOnDisk("status: To Do", "status: In Progress")
        let mine = changed(base, edit.mine)
        let outcome = try await disk.save(mine, base: base, in: "home")
        #expect(outcome.conflict == nil)
        #expect(outcome.task == changed(mine) { $0.status = "In Progress" })
        #expect(board.read(path) == example
            .replacingOccurrences(of: "status: To Do", with: "status: In Progress")
            .replacingOccurrences(of: edit.old, with: edit.new))
        #expect(try await load() == outcome.task)
    }

    @Test("T04-01 A save changes no other file")
    func saveChangesNoOtherFile() async throws {
        let base = try await open()
        board.write("home/attachments/a1/x.png", "x")
        board.write("work/project.md", "---\nname: Work\n---\n")
        board.write("work/a1.md", example)
        let before = board.items()
        _ = try await disk.save(changed(base) { $0.title = "Two" }, base: base, in: "home")
        let after = board.items()
        #expect(Set(after.keys) == Set(before.keys))
        #expect(before.filter { $0.key != "home" && after[$0.key] != $0.value }.keys.sorted() == [path])
    }

    @Test("T04-02 A conflict has both versions, and the file does not change")
    func conflictKeepsBothVersions() async throws {
        let base = try await open()
        try changeOnDisk("Old text", "Theirs")
        let theirs = changed(base) { $0.description = "Theirs\n" }
        let mine = changed(base) { $0.description = "Mine\n" }
        let before = board.items()
        let outcome = try await disk.save(mine, base: base, in: "home")
        let conflict = try #require(outcome.conflict)
        #expect(conflict.key == TaskKey(project: "home", id: "a1"))
        #expect(conflict.fields == [.description])
        #expect(conflict.mine == mine)
        #expect(conflict.theirs == theirs)
        #expect(conflict.mineText == example.replacingOccurrences(of: "Old text", with: "Mine"))
        #expect(outcome.task == theirs)
        #expect(board.items() == before)
    }

    @Test("T04-06 Two fields in conflict stay as on disk, and a third change is saved")
    func thirdChangeIsSaved() async throws {
        let base = try await open()
        try changeOnDisk("title: One", "title: Theirs")
        try changeOnDisk("Old text", "Theirs")
        try changeOnDisk("priority: high", "priority: low")
        let onDisk = board.read(path)
        let theirs = try await load()
        let mine = changed(base) {
            $0.title = "Mine"
            $0.description = "Mine\n"
            $0.tags = ["Bug"]
        }
        let outcome = try await disk.save(mine, base: base, in: "home")
        let conflict = try #require(outcome.conflict)
        #expect(conflict.fields == [.title, .description])
        #expect(conflict.mine == mine)
        #expect(conflict.theirs.title == "Theirs")
        #expect(conflict.theirs.description == "Theirs\n")
        #expect(try TaskFile.decode(conflict.mineText, id: "a1", defaultStatus: "To Do") == mine)
        #expect(conflict.mineText.contains("# A comment of the Agent\nowner: codex\n"))
        #expect(outcome.task == changed(theirs) { $0.tags = ["Bug"] })
        #expect(board.read(path) == onDisk.replacingOccurrences(of: "tags: [Files]", with: "tags: [Bug]"))
    }

    @Test("T04-07 A save without a change does not write the file", arguments: formats)
    func saveWithoutAChange(_ text: String) async throws {
        let base = try await open(text)
        let before = board.items()
        let outcome = try await disk.save(base, base: base, in: "home")
        #expect(outcome.conflict == nil)
        #expect(outcome.task == base)
        #expect(board.items() == before)
    }

    @Test("T04-07 A save with only a change of an Agent does not write the file")
    func onlyAnAgentChanged() async throws {
        let base = try await open()
        try changeOnDisk("title: One", "title: Theirs")
        let before = board.items()
        let outcome = try await disk.save(base, base: base, in: "home")
        #expect(outcome.conflict == nil)
        #expect(outcome.task == changed(base) { $0.title = "Theirs" })
        #expect(board.items() == before)
    }

    @Test("T04-07 A save of a value that is already on disk does not write the file")
    func valueIsAlreadyOnDisk() async throws {
        let base = try await open()
        try changeOnDisk("title: One", "title: Two")
        let before = board.items()
        let mine = changed(base) { $0.title = "Two" }
        let outcome = try await disk.save(mine, base: base, in: "home")
        #expect(outcome.conflict == nil)
        #expect(outcome.task == mine)
        #expect(board.items() == before)
    }

    @Test("T04-08 An unknown key that an Agent changes, adds or removes during an edit is as the Agent wrote it", arguments: [
        ("owner: codex\n", "owner: claude\n"),
        ("owner: codex\n", "owner: codex\nbranch: ticket/04\nlinks:\n  - {a: b}\n  - c\n"),
        ("# A comment of the Agent\nowner: codex\n", "# A new comment\n"),
    ])
    func unknownKeyStays(_ old: String, _ new: String) async throws {
        let base = try await open()
        try changeOnDisk(old, new)
        let mine = changed(base) { $0.title = "Two" }
        let outcome = try await disk.save(mine, base: base, in: "home")
        #expect(outcome == SaveOutcome(task: mine, conflict: nil))
        #expect(board.read(path) == example
            .replacingOccurrences(of: old, with: new)
            .replacingOccurrences(of: "title: One", with: "title: Two"))
    }

    @Test("T04-09 A file that an Agent removes is written again with all fields of the person")
    func removedFileIsWrittenAgain() async throws {
        let base = try await open()
        try removeFile()
        let mine = changed(base) {
            $0.title = "Two"
            $0.description = "Mine\n"
        }
        let outcome = try await disk.save(mine, base: base, in: "home")
        #expect(outcome == SaveOutcome(task: mine, conflict: nil))
        #expect(board.names(in: "home") == ["a1.md", "b2.md", "project.md"])
        #expect(try await load() == mine)
    }

    @Test("T04-10 A file that becomes broken is not written over, and the save works after a repair", arguments: [
        ("", .missingHeader),
        ("broken", .missingHeader),
        ("---\ntitle: One\n", .unclosedHeader),
        ("---\ntitle: One\n<<<<<<< HEAD\n---\n", .badLine(3)),
        ("---\nstatus: To Do\n---\n", .missingKey("title")),
        ("---\ntitle: One\ndue: tomorrow\n---\n", .badValue(key: "due", value: "tomorrow")),
    ] as [(String, FormatError)])
    func neverOverwritesABrokenFile(_ text: String, _ error: FormatError) async throws {
        let base = try await open()
        let mine = changed(base) { $0.title = "Two" }
        board.write(path, text)
        let before = board.items()
        await #expect(throws: error) { try await disk.save(mine, base: base, in: "home") }
        #expect(board.items() == before)

        board.write(path, example)
        #expect(try await disk.save(mine, base: base, in: "home").task == mine)
    }

    @Test("T04-10 A file that is not UTF-8 is not written over")
    func neverOverwritesOtherText() async throws {
        let base = try await open()
        board.write(path, Data(example.utf8) + Data([0xFF, 0xFE]))
        let before = board.items()
        let error = await #expect(throws: (any Error).self) {
            try await disk.save(changed(base) { $0.title = "Two" }, base: base, in: "home")
        }
        #expect(isReadable(try #require(error)))
        #expect(board.items() == before)
    }

    @Test("T04-10 A file that becomes a link is not written over")
    func neverOverwritesALink() async throws {
        let base = try await open()
        try removeFile()
        board.write("other/a1.md", example)
        board.link(path, to: "other/a1.md")
        let before = board.items()
        let error = await #expect(throws: (any Error).self) {
            try await disk.save(changed(base) { $0.title = "Two" }, base: base, in: "home")
        }
        #expect(isReadable(try #require(error)))
        #expect(board.items() == before)
    }

    @Test("T04-10 A file without read permission is not a removed file, and is not written over")
    func neverOverwritesAnUnreadableFile() async throws {
        let base = try await open()
        let before = board.items()
        board.setPermissions(0o000, of: path)
        let error = await #expect(throws: (any Error).self) {
            try await disk.save(changed(base) { $0.title = "Two" }, base: base, in: "home")
        }
        #expect(isReadable(try #require(error)))
        board.setPermissions(0o644, of: path)
        #expect(board.items() == before)
    }

    @Test("T04-11 A Project folder without write permission gives an error, and the save works when it has it again",
          arguments: [0o500, 0o000], [false, true])
    func folderWithoutWritePermission(_ permissions: Int, _ isRemoved: Bool) async throws {
        let base = try await open()
        let mine = changed(base) { $0.title = "Two" }
        if isRemoved { try removeFile() }
        let before = board.items()
        board.setPermissions(permissions, of: "home")
        defer { board.setPermissions(0o755, of: "home") }
        let error = await #expect(throws: (any Error).self) {
            try await disk.save(mine, base: base, in: "home")
        }
        #expect(isReadable(try #require(error)))
        board.setPermissions(0o755, of: "home")
        #expect(board.items() == before)

        #expect(try await disk.save(mine, base: base, in: "home") == SaveOutcome(task: mine, conflict: nil))
        #expect(try await load() == mine)
    }

    @Test("T04-22 One edit in a file with Windows line ends keeps all line ends", arguments: edits)
    func windowsLineEndsStay(_ edit: DiskEdit) async throws {
        let windows = example.replacingOccurrences(of: "\n", with: "\r\n")
        let base = try await open(windows)
        let mine = changed(base, edit.mine)
        let outcome = try await disk.save(mine, base: base, in: "home")
        #expect(outcome == SaveOutcome(task: mine, conflict: nil))
        #expect(board.read(path) == windows.replacingOccurrences(of: edit.old, with: edit.new))
    }

    @Test("T04-22 An Agent that changes only the line ends during an edit makes no conflict")
    func newLineEndsAreNoConflict() async throws {
        let base = try await open()
        let windows = example.replacingOccurrences(of: "\n", with: "\r\n")
        board.write(path, windows)
        let mine = changed(base) { $0.description = "One\nTwo\n" }
        let outcome = try await disk.save(mine, base: base, in: "home")
        #expect(outcome == SaveOutcome(task: mine, conflict: nil))
        #expect(board.read(path) == windows.replacingOccurrences(of: "Old text", with: "One\r\nTwo"))
    }

    private func expectRefusal(_ mine: BoardTask, base: BoardTask) async throws {
        let before = board.items()
        let error = await #expect(throws: (any Error).self) {
            try await disk.save(mine, base: base, in: "home")
        }
        #expect(isReadable(try #require(error)))
        #expect(board.items() == before)
    }

    @Test("T04-62 A removed file is not made again when the person changed nothing or only the position",
          arguments: [1000, 1500, nil] as [Double?], [example, "---\ntitle: One\nstatus: Waiting\n---\n"])
    func removedFileWithoutAChangeStaysRemoved(_ order: Double?, _ text: String) async throws {
        let base = try await open(text)
        try removeFile()
        let before = board.items()
        let mine = changed(base) { $0.order = order }
        let outcome = try await disk.save(mine, base: base, in: "home")
        #expect(outcome.task == mine)
        #expect(outcome.conflict == nil)
        #expect(board.items() == before)
    }

    @Test("T04-09 A removed file is written again when one field and the position change",
          arguments: edits.filter { $0.name != "order" })
    func removedFileIsWrittenAgainForEachField(_ edit: DiskEdit) async throws {
        let base = try await open()
        try removeFile()
        let mine = changed(base) {
            edit.mine(&$0)
            $0.order = 1500
        }
        #expect(try await disk.save(mine, base: base, in: "home") == SaveOutcome(task: mine, conflict: nil))
        #expect(try await load() == mine)
    }

    @Test("T04-09 A removed file is written again when only the Status changes")
    func removedFileIsWrittenAgainForTheStatus() async throws {
        let base = try await open()
        try removeFile()
        let mine = changed(base) { $0.status = "Done" }
        #expect(try await disk.save(mine, base: base, in: "home") == SaveOutcome(task: mine, conflict: nil))
        #expect(try await load() == mine)
    }

    @Test("T04-35 An empty title is an error, and the file does not change",
          arguments: ["", "   ", "\t", "\n"], [false, true])
    func emptyTitleIsRefused(_ title: String, _ isRemoved: Bool) async throws {
        let base = try await open()
        if isRemoved { try removeFile() }
        try await expectRefusal(changed(base) { $0.title = title }, base: base)
    }

    @Test("T04-36 A position that is not a finite number is an error, and the file does not change",
          arguments: [Double.nan, .infinity, -.infinity], [false, true])
    func positionMustBeFinite(_ order: Double, _ isRemoved: Bool) async throws {
        let base = try await open()
        if isRemoved { try removeFile() }
        try await expectRefusal(changed(base) { $0.order = order }, base: base)
    }

    @Test("T04-37 A save without a change does not add a Status or correct the header ID", arguments: [
        "---\ntitle: One\n---\n\nText\n",
        "---\ntitle: One\nstatus:\n---\n",
        "---\nid: zz\ntitle: One\nstatus: To Do\n---\n",
        "---\nid: zz\ntitle: One\n---\n",
    ])
    func headerIsNotCorrectedWithoutAChange(_ text: String) async throws {
        let base = try await open(text)
        let before = board.items()
        #expect(try await disk.save(base, base: base, in: "home") == SaveOutcome(task: base, conflict: nil))
        #expect(board.items() == before)
    }

    @Test("T04-38 A read-only Task file is an error and does not change, and the save works when it is writable again")
    func readOnlyFileIsNotReplaced() async throws {
        let base = try await open()
        let mine = changed(base) { $0.title = "Two" }
        board.setPermissions(0o444, of: path)
        try await expectRefusal(mine, base: base)

        board.setPermissions(0o644, of: path)
        #expect(try await disk.save(mine, base: base, in: "home") == SaveOutcome(task: mine, conflict: nil))
        #expect(try await load() == mine)
    }

    @Test("T04-39 A Description with Windows line ends is the same after the save and after a reload",
          arguments: ["\n", "\r\n"], [false, true])
    func windowsTextFromTheClipboard(_ lineEnd: String, _ isRemoved: Bool) async throws {
        let base = try await open(example.replacingOccurrences(of: "\n", with: lineEnd))
        if isRemoved { try removeFile() }
        let mine = changed(base) { $0.description = "One\r\n\r\nTwo\r\n" }
        let outcome = try await disk.save(mine, base: base, in: "home")
        #expect(outcome.conflict == nil)
        #expect(outcome.task == changed(base) { $0.description = "One\n\nTwo\n" })
        #expect(try await load() == outcome.task)
    }

    @Test("T04-40 A removed Project folder is an error, and the save makes no new folder")
    func removedProjectFolderIsNotMadeAgain() async throws {
        let base = try await open()
        try FileManager.default.removeItem(at: board.root.appending(path: "home"))
        try await expectRefusal(changed(base) { $0.title = "Two" }, base: base)
        #expect(board.names(in: "") == [])
    }

    @Test("T04-63 A Task without its Status line gets the first Status of the Project when a different field is saved",
          arguments: ["Done", "In Progress", "Waiting"], ["", "status:\n"])
    func removedStatusBecomesTheFirstStatus(_ status: String, _ line: String) async throws {
        let base = try await open(example.replacingOccurrences(of: "To Do", with: status))
        board.write("home/project.md", "---\nname: Home\nstatuses:\n  - Ideas\n  - In Progress\n  - Done\n---\n")
        try changeOnDisk("status: \(status)\n", line)
        let mine = changed(base) { $0.title = "Two" }
        let outcome = try await disk.save(mine, base: base, in: "home")
        #expect(outcome == SaveOutcome(task: changed(mine) { $0.status = "Ideas" }, conflict: nil))
        #expect(board.read(path).contains("title: Two\n"))
        #expect(try await load() == outcome.task)
    }
}
