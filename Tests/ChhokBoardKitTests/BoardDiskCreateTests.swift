@testable import ChhokBoardKit
import Foundation
import Synchronization
import Testing

private let home = "---\nname: Home\n---\n"

@Suite struct BoardDiskCreateTests {
    private let board = TemporaryBoard()

    private var disk: BoardDisk { BoardDisk(root: board.root) }

    private func isReadable(_ error: any Error) -> Bool {
        let message = error.localizedDescription
        return !message.isEmpty && !["ChhokBoardKit", "DiskError", "FormatError"].contains { message.contains($0) }
    }

    private func createAndLoad(_ title: String, status: String = "To Do", order: Double? = 1000) async throws -> BoardTask {
        board.write("home/project.md", home)
        let created = try await disk.createTask(titled: title, status: status, order: order, in: "home")
        let snapshot = try await disk.load()
        #expect(snapshot.problems == [])
        #expect(snapshot.tasks == [TaskKey(project: "home", id: created.id): created])
        return try #require(snapshot.tasks.values.first)
    }

    private func expectRefusal(
        titled title: String = "New", status: String = "To Do", order: Double? = 1000,
        in project: String = "home", on disk: BoardDisk? = nil
    ) async throws {
        let disk = disk ?? self.disk
        let before = board.items()
        let error = await #expect(throws: (any Error).self) {
            try await disk.createTask(titled: title, status: status, order: order, in: project)
        }
        #expect(isReadable(try #require(error)))
        #expect(board.items() == before)
    }

    private func createManyTasks() async throws -> Set<String> {
        let disk = disk
        var ids = Set<String>()
        for index in 0..<120 {
            ids.insert(try await disk.createTask(titled: "New \(index)", status: "To Do", order: nil, in: "home").id)
        }
        #expect(ids.count == 120)
        return ids
    }

    private static let tenthOfAllIDs: [String] = {
        let letters = "abcdefghijklmnopqrstuvwxyz"
        return letters.flatMap { first in
            letters.flatMap { second in (0...9).map { "\(first)0\(second)\($0)" } }
        }
    }()

    @Test("T03-01 A Task in a new Project is a valid file that loads as the same Task")
    func newTaskLoadsAsTheSameTask() async throws {
        let project = try await disk.createProject(named: "Home Server", icon: "server", repository: nil)
        let created = try await disk.createTask(titled: "Buy milk", status: "In Progress", order: 1000, in: project.id)

        var expected = BoardTask(id: created.id, title: "Buy milk", status: "In Progress")
        expected.order = 1000
        #expect(created == expected)

        let snapshot = try await disk.load()
        #expect(snapshot.problems == [])
        #expect(snapshot.projects == [project])
        #expect(snapshot.tasks == [TaskKey(project: project.id, id: created.id): expected])
    }

    @Test("T03-01 The file has the name of the ID and only the header lines that the Task needs")
    func newFileHasTheFormatOfThePlan() async throws {
        let created = try await createAndLoad("Buy milk")
        #expect(board.names(in: "home") == ["\(created.id).md", "project.md"].sorted())
        #expect(created.id.count == 4)
        #expect(created.id.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber) })
        let lines = board.read("home/\(created.id).md").split(separator: "\n").map(String.init)
        #expect(lines == ["---", "id: \(created.id)", "title: Buy milk", "status: To Do", "order: 1000", "---"])
    }

    @Test("T03-01 A new Task changes no other file")
    func newTaskChangesNoOtherFile() async throws {
        board.write("home/project.md", home)
        board.write("home/a1b2.md", "---\ntitle: Old\nowner: me\n---\n\nText\n")
        board.write("home/attachments/a1b2/x.png", "x")
        board.write("work/project.md", "---\nname: Work\n---\n")
        let before = board.items()
        let created = try await disk.createTask(titled: "New", status: "To Do", order: 0, in: "home")
        let after = board.items()
        #expect(Set(after.keys).subtracting(before.keys) == ["home/\(created.id).md"])
        #expect(before.filter { $0.key != "home" && after[$0.key] != $0.value }.keys.sorted() == [])
    }

    @Test("T03-02 A title with special signs is the same after a restart", arguments: [
        "Fix: the \"Save\" button", "Fix #12 # not a comment", "#hashtag", "\"All in quotes\"", "'One' and \"two\"",
        "বাজার: দুধ ও চাল", "It's done", "Ends with colon:", "- [ ] A list", "[a, b]", "{a: b}", "---",
        "true", "null", "123", "C:\\new\\table", "a | b", "@home 100% & more", "👩‍👩‍👧 Family", "Tab\there",
    ])
    func titleIsTheSameAfterARestart(_ title: String) async throws {
        #expect(try await createAndLoad(title).title == title)
    }

    @Test("T03-02 Each line break in a title becomes one space", arguments: [
        ("Call mom\nand dad", "Call mom and dad"),
        ("Call mom\r\nand dad", "Call mom and dad"),
        ("Call mom\rand dad", "Call mom and dad"),
        ("One\ntwo\r\nthree", "One two three"),
        ("Title\nstatus: Done", "Title status: Done"),
        ("Title\n---\nText", "Title --- Text"),
        ("বাজার\nদুধ", "বাজার দুধ"),
    ])
    func lineBreakBecomesASpace(_ title: String, _ expected: String) async throws {
        let loaded = try await createAndLoad(title)
        #expect(loaded.title == expected)
        #expect(loaded.status == "To Do")
        #expect(loaded.description == "")
    }

    @Test("T03-03 A title with only spaces gives an error, and no file is created", arguments: [
        "", " ", "     ", "\t", "\n", " \r\n\t ", "\u{A0}",
    ])
    func titleWithOnlySpacesCreatesNothing(_ title: String) async throws {
        board.write("home/project.md", home)
        try await expectRefusal(titled: title)
    }

    @Test("T03-04 A title with 500 characters is complete in the file", arguments: ["a", "Word ", "ক", "👩‍👩‍👧"])
    func longTitleIsComplete(_ part: String) async throws {
        let title = String(String(repeating: part, count: 500).prefix(499)) + "z"
        try #require(title.count == 500)
        let loaded = try await createAndLoad(title)
        #expect(loaded.title == title)
        #expect(board.read("home/\(loaded.id).md").contains(title))
    }

    @Test("T03-05 A new ID is never the name of a file that does not load, and the old file stays", .timeLimit(.minutes(2)))
    func newIDAvoidsFilesThatDoNotLoad() async throws {
        board.write("home/project.md", home)
        let folder = board.root.appending(path: "home")
        let old = Dictionary(uniqueKeysWithValues: Self.tenthOfAllIDs.enumerated().map { index, id in
            (index.isMultiple(of: 2) ? "\(id).md" : "\(id.uppercased()).MD", Data("mine \(id)".utf8))
        })
        for (name, content) in old { try content.write(to: folder.appending(path: name)) }

        let new = Set(try await createManyTasks().map { "\($0).md" })
        #expect(Set(board.names(in: "home")) == new.union(old.keys).union(["project.md"]))
        let changed = try old.filter { try Data(contentsOf: folder.appending(path: $0.key)) != $0.value }
        #expect(changed.keys.sorted() == [])
    }

    @Test("T03-06 Tasks that are made at the same moment get their own files", arguments: [true, false])
    func tasksMadeAtTheSameMoment(_ sharesDisk: Bool) async throws {
        board.write("home/project.md", home)
        let root = board.root
        let shared = disk
        let created = try await withThrowingTaskGroup(of: BoardTask.self) { group in
            for index in 0..<50 {
                group.addTask {
                    try await (sharesDisk ? shared : BoardDisk(root: root)).createTask(
                        titled: "Task \(index)", status: "To Do", order: Double(index), in: "home"
                    )
                }
            }
            return try await group.reduce(into: [TaskKey: BoardTask]()) {
                $0[TaskKey(project: "home", id: $1.id)] = $1
            }
        }
        #expect(created.count == 50)
        #expect(Set(created.values.map(\.title)).count == 50)
        #expect(board.names(in: "home").count == 51)
        #expect(try await disk.load().tasks == created)
    }

    @Test("T03-07 The order of a new Task is the same after a restart", arguments: [
        1000, 0, -1000, 0.5, -0.0005, 1e-9, 123456789.125, nil,
    ] as [Double?])
    func orderIsTheSameAfterARestart(_ order: Double?) async throws {
        #expect(try await createAndLoad("A", order: order).order == order)
    }

    @Test("T03-07 A new Task with a lower order is first in its column after a restart")
    func lowerOrderIsFirst() async throws {
        board.write("home/project.md", home)
        board.write("home/a1.md", "---\ntitle: Old\nstatus: To Do\norder: 1000\n---\n")
        board.write("home/a0.md", "---\ntitle: No order\nstatus: To Do\n---\n")
        _ = try await disk.createTask(titled: "New", status: "To Do", order: 0, in: "home")
        let tasks = try await disk.load().tasks.values
        #expect(BoardOrder.sorted(Array(tasks)).map(\.title) == ["New", "Old", "No order"])
    }

    @Test("T03-08 A new Task in a closed Status is closed after a restart")
    func newTaskInAClosedStatus() async throws {
        let loaded = try await createAndLoad("Already done", status: "Done")
        #expect(loaded.status == "Done")
        let project = try #require(try await disk.load().projects.first)
        #expect(project.status(named: loaded.status)?.closed == true)
    }

    @Test("T03-09 A Project folder that was deleted gives an error, and stays deleted")
    func deletedProjectGivesAnError() async throws {
        let disk = disk
        let gone = try await disk.createProject(named: "Gone", icon: "board", repository: nil)
        board.write("home/project.md", home)
        _ = try await disk.load()
        try FileManager.default.removeItem(at: board.root.appending(path: gone.id))

        let error = await #expect(throws: (any Error).self) {
            try await disk.createTask(titled: "Lost", status: "To Do", order: 1000, in: gone.id)
        }
        #expect(isReadable(try #require(error)))
        #expect(board.names(in: "") == ["home"])

        let created = try await disk.createTask(titled: "Works", status: "To Do", order: 1000, in: "home")
        #expect(try await disk.load().tasks.values.map(\.id) == [created.id])
    }

    @Test("T03-09 A Central Folder that was deleted gives an error, and the Project does not come back")
    func deletedCentralFolderGivesAnError() async throws {
        board.write("board/home/project.md", home)
        let disk = BoardDisk(root: board.root.appending(path: "board"))
        _ = try await disk.load()
        try FileManager.default.removeItem(at: board.root.appending(path: "board"))
        let error = await #expect(throws: (any Error).self) {
            try await disk.createTask(titled: "Lost", status: "To Do", order: 1000, in: "home")
        }
        #expect(isReadable(try #require(error)))
        #expect(board.items()["board/home"] == nil)
    }

    @Test("T03-10 A Project folder without write permission gives an error, and works when it has it again",
          .timeLimit(.minutes(1)), arguments: [0o500, 0o000])
    func folderWithoutWritePermission(_ permissions: Int) async throws {
        board.write("home/project.md", home)
        let disk = disk
        board.setPermissions(permissions, of: "home")
        defer { board.setPermissions(0o755, of: "home") }
        let error = await #expect(throws: (any Error).self) {
            try await disk.createTask(titled: "Keep me", status: "To Do", order: 1000, in: "home")
        }
        #expect(isReadable(try #require(error)))
        board.setPermissions(0o755, of: "home")
        #expect(board.names(in: "home") == ["project.md"])
        _ = try await disk.createTask(titled: "Keep me", status: "To Do", order: 1000, in: "home")
        #expect(try await disk.load().tasks.values.map(\.title) == ["Keep me"])
    }

    @Test("T03-19 A new ID is never the name of an old Attachments folder", .timeLimit(.minutes(2)))
    func newIDAvoidsOldAttachments() async throws {
        board.write("home/project.md", home)
        let folders = Self.tenthOfAllIDs.enumerated().map { $0.isMultiple(of: 2) ? $1 : $1.uppercased() }
        for name in folders { board.makeFolder("home/attachments/\(name)") }

        let ids = try await createManyTasks()
        #expect(ids.intersection(Self.tenthOfAllIDs) == [])
        #expect(board.names(in: "home/attachments") == folders.sorted())
    }

    @Test("T03-20 A new ID is never the name of a folder or a broken link", .timeLimit(.minutes(2)))
    func newIDAvoidsFoldersAndBrokenLinks() async throws {
        board.write("home/project.md", home)
        board.makeFolder("outside")
        for (index, id) in Self.tenthOfAllIDs.enumerated() {
            if index.isMultiple(of: 2) {
                board.makeFolder("home/\(id).md")
            } else {
                board.link("home/\(id).md", to: "outside/\(id).md")
            }
        }

        let ids = try await createManyTasks()
        #expect(ids.intersection(Self.tenthOfAllIDs) == [])
        #expect(board.names(in: "outside") == [])
        let types = try Self.tenthOfAllIDs.enumerated().filter { index, id in
            let path = board.root.appending(path: "home/\(id).md").path
            let type = try FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType
            return type != (index.isMultiple(of: 2) ? .typeDirectory : .typeSymbolicLink)
        }
        #expect(types.map(\.element) == [])
    }

    @Test("T03-21 Line breaks in a row become one space, and the ends of a title are trimmed", arguments: [
        ("One\n\ntwo", "One two"),
        ("One\r\n\r\n\r\ntwo", "One two"),
        ("One\n\r\u{2028}\u{2029}\u{85}two", "One two"),
        ("One\u{2028}two", "One two"),
        ("One\u{2029}two", "One two"),
        ("One\u{85}two", "One two"),
        ("\nCall mom", "Call mom"),
        ("Call mom\n", "Call mom"),
        ("\r\n\r\nCall mom\r\n\r\n", "Call mom"),
        ("\u{2028}Call mom\u{2029}", "Call mom"),
        ("\u{85}Call mom\u{85}", "Call mom"),
        ("  Call mom \n ", "Call mom"),
        ("Two  spaces", "Two  spaces"),
    ])
    func lineBreaksInARowAndAtTheEnds(_ title: String, _ expected: String) async throws {
        #expect(try await createAndLoad(title).title == expected)
    }

    @Test("T03-21 A title with only line breaks gives an error, and no file is created", arguments: [
        "\n\n", "\u{2028}", "\u{2029}", "\u{85}", " \u{85}\u{2028} ",
    ])
    func titleWithOnlyLineBreaks(_ title: String) async throws {
        board.write("home/project.md", home)
        try await expectRefusal(titled: title)
    }

    @Test("T03-22 A folder without a project.md that loads gives an error, and no file is created", arguments: [
        nil, "", "No header\n", "---\nicon: board\n---\n", "---\nname: Home\n",
        "---\nname: Home\nstatuses:\n  - A | blue | open\n---\n",
    ])
    func projectThatDoesNotLoad(_ text: String?) async throws {
        board.write("home/a1b2.md", "---\ntitle: Old\n---\n")
        if let text { board.write("home/project.md", text) }
        try await expectRefusal()
    }

    @Test("T03-22 A project.md that is a link or not UTF-8 gives an error, and no file is created")
    func projectFileThatCannotBeRead() async throws {
        board.write("outside.md", home)
        board.link("home/project.md", to: "outside.md")
        board.write("work/project.md", Data("---\nname: ".utf8) + Data([0xFF]) + Data("\n---\n".utf8))
        try await expectRefusal(in: "home")
        try await expectRefusal(in: "work")
    }

    @Test("T03-23 A Project that is not a folder in the Central Folder gives an error, and no file is created", arguments: [
        "../x", "", ".", "..", "../", "home/../../x", "linked",
    ])
    func projectOutsideTheCentralFolder(_ project: String) async throws {
        for folder in ["", "x/", "board/", "board/home/"] { board.write("\(folder)project.md", home) }
        board.link("board/linked", to: "x")
        try await expectRefusal(in: project, on: BoardDisk(root: board.root.appending(path: "board")))
    }

    @Test("T03-23 A Central Folder that is a link still takes new Tasks")
    func centralFolderIsALink() async throws {
        board.write("real/home/project.md", home)
        board.link("board", to: "real")
        let disk = BoardDisk(root: board.root.appending(path: "board"))
        let created = try await disk.createTask(titled: "New", status: "To Do", order: 1000, in: "home")
        #expect(board.names(in: "real/home") == ["\(created.id).md", "project.md"].sorted())
    }

    @Test("T03-24 A Status that the Project does not have gives an error, and no file is created", arguments: [
        "Blocked", "", "to do", "To Do ", "To Do\n",
    ])
    func unknownStatus(_ status: String) async throws {
        board.write("home/project.md", home)
        try await expectRefusal(status: status)
    }

    @Test("T03-24 A new Task can have only the Statuses of its own Project")
    func statusesOfTheProject() async throws {
        board.write("home/project.md", "---\nname: Home\nstatuses:\n  - Idea | blue\n  - Shipped | green | closed\n---\n")
        try await expectRefusal(status: "To Do")
        try await expectRefusal(status: "Done")
        for status in ["Idea", "Shipped"] {
            let created = try await disk.createTask(titled: "New", status: status, order: 1000, in: "home")
            #expect(created.status == status)
        }
    }

    @Test("T03-25 An order that is not a finite number gives an error, and no file is created", arguments: [
        Double.nan, -Double.nan, Double.signalingNaN, Double.infinity, -Double.infinity,
    ])
    func orderThatIsNotFinite(_ order: Double) async throws {
        board.write("home/project.md", home)
        try await expectRefusal(order: order)
    }

    @Test("T03-33 An item that appears with the new ID after the list was read stays, and the Task gets another ID",
          .timeLimit(.minutes(1)), arguments: ["file", "link"])
    func newIDAppearsAfterTheListWasRead(_ kind: String) async throws {
        board.write("home/project.md", home)
        let lists = Mutex<[Set<String>]>([])
        let disk = BoardDisk(root: board.root) { [board] used in
            let call = lists.withLock {
                $0.append(used)
                return $0.count
            }
            if call > 1 { return "c3d4" }
            if kind == "file" {
                board.write("home/a1b2.md", "Text of another program")
            } else {
                board.link("home/a1b2.md", to: "outside.md")
            }
            return "a1b2"
        }

        let created = try await disk.createTask(titled: "New", status: "To Do", order: 1000, in: "home")
        #expect(created.id == "c3d4")
        #expect(board.names(in: "home") == ["a1b2.md", "c3d4.md", "project.md"])
        #expect(board.names(in: "") == ["home"])
        let other = try #require(board.items()["home/a1b2.md"])
        #expect(other.type == (kind == "file" ? .typeRegular : .typeSymbolicLink))
        if kind == "file" { #expect(board.read("home/a1b2.md") == "Text of another program") }
        #expect(lists.withLock { $0.map { $0.contains("a1b2") } } == [false, true])
        #expect(try await disk.load().tasks[TaskKey(project: "home", id: "c3d4")] == created)
    }
}
