import ChhokBoardKit
import Foundation
import Testing

private let home = "---\nname: Home\n---\n"

private func task(_ title: String) -> String {
    "---\ntitle: \(title)\n---\n"
}

@Suite struct BoardDiskLoadTests {
    private let board = TemporaryBoard()

    private func load() async throws -> BoardSnapshot {
        try await BoardDisk(root: board.root).load()
    }

    private func key(_ id: String, in project: String = "home") -> TaskKey {
        TaskKey(project: project, id: id)
    }

    private func isReadable(_ message: String) -> Bool {
        let codeNames = ["ChhokBoardKit", "FormatError", "missingHeader", "unclosedHeader", "badLine", "badValue", "missingKey"]
        return !message.isEmpty && !codeNames.contains { message.contains($0) }
    }

    private func problem(_ text: String) async throws -> String {
        board.write("home/project.md", home)
        board.write("home/c3d4.md", text)
        let snapshot = try await load()
        try #require(snapshot.problems.map(\.path) == ["home/c3d4.md"])
        return snapshot.problems[0].message
    }

    @Test("T01-29 T01-31 One broken file does not hide the board")
    func oneBrokenFileDoesNotHideTheBoard() async throws {
        board.write("home/project.md", home)
        board.write("home/a1b2.md", task("Good"))
        board.write("home/c3d4.md", "---\ntitle: Bad\ndue: tomorrow\n---\n")
        board.write("home/attachments/a1b2/x.png", "x")
        board.write("home/.hidden.md", "x")
        let snapshot = try await load()
        #expect(snapshot.projects.map(\.name) == ["Home"])
        #expect(snapshot.tasks.count == 1)
        #expect(snapshot.problems == [
            FileProblem(path: "home/c3d4.md", message: "The value of due is not correct: tomorrow"),
        ])
        #expect(snapshot.attachments[key("a1b2")]?.first?.link == "attachments/a1b2/x.png")
    }

    @Test("T01-29 A broken Task between good Tasks is the only one that does not load")
    func goodTasksLoadAroundABrokenTask() async throws {
        board.write("home/project.md", home)
        board.write("work/project.md", "---\nname: Work\n---\n")
        board.write("home/a1.md", task("First"))
        board.write("home/b2.md", "No header\n")
        board.write("home/c3.md", task("Last"))
        board.write("work/b2.md", task("Same ID"))
        let snapshot = try await load()
        #expect(snapshot.tasks.mapValues(\.title) == [
            key("a1"): "First", key("c3"): "Last", key("b2", in: "work"): "Same ID",
        ])
        #expect(snapshot.problems.map(\.path) == ["home/b2.md"])
    }

    @Test("T01-29 The message of a wrong value names the key and the value", arguments: [
        ("priority", "soon"), ("due", "2026-02-30"), ("order", "nan"),
    ])
    func messageNamesTheKeyAndTheValue(_ name: String, _ value: String) async throws {
        let message = try await problem("---\ntitle: A\n\(name): \(value)\n---\n")
        #expect(message == "The value of \(name) is not correct: \(value)")
    }

    @Test("T01-29 The message of a missing title names the key")
    func messageNamesTheMissingKey() async throws {
        let message = try await problem("---\nstatus: To Do\n---\n")
        #expect(isReadable(message))
        #expect(message.contains("title"))
    }

    @Test("T01-29 The message of a wrong header line has the line number")
    func messageHasTheLineNumber() async throws {
        let message = try await problem("---\ntitle: A\nstatus: To Do\nno colon here\n---\n")
        #expect(isReadable(message))
        #expect(message.contains("4"))
    }

    @Test("T01-29 No header and an open header have two different messages")
    func headerMessagesAreDifferent() async throws {
        let missing = try await problem("Hello\n")
        let open = try await problem("---\ntitle: A\n")
        #expect(isReadable(missing))
        #expect(isReadable(open))
        #expect(missing != open)
    }

    @Test("T01-11 A Task file that is not UTF-8 is a file problem", arguments: [
        Data("---\ntitle: ".utf8) + Data([0xFF, 0xC3]) + Data("\n---\n".utf8),
        Data("---\ntitle: A\n---\n\n".utf8) + Data([0xE0, 0xA6]),
        Data([0xFF, 0xFE]) + task("A").data(using: .utf16LittleEndian)!,
    ])
    func taskThatIsNotUTF8IsAProblem(_ data: Data) async throws {
        board.write("home/project.md", home)
        board.write("home/a1.md", task("Good"))
        board.write("home/b2.md", data)
        let snapshot = try await load()
        #expect(snapshot.tasks.mapValues(\.title) == [key("a1"): "Good"])
        #expect(snapshot.problems.map(\.path) == ["home/b2.md"])
        #expect(snapshot.problems.allSatisfy { isReadable($0.message) })
    }

    @Test("T01-11 T01-30 A project.md that is not UTF-8 is a file problem")
    func projectThatIsNotUTF8IsAProblem() async throws {
        board.write("home/project.md", home)
        board.write("other/project.md", Data("---\nname: ".utf8) + Data([0xFF]) + Data("\n---\n".utf8))
        let snapshot = try await load()
        #expect(snapshot.projects.map(\.id) == ["home"])
        #expect(snapshot.problems.map(\.path) == ["other/project.md"])
        #expect(snapshot.problems.allSatisfy { isReadable($0.message) })
    }

    @Test("T01-30 A broken project.md is one problem, and the other Projects load", arguments: [
        ("---\nicon: board\n---\n", ["name"]),
        ("---\nname: B\nstatuses:\n  - A | blue | open\n---\n", ["statuses", "A | blue | open"]),
        ("---\nname: B\nwrong\n---\n", ["3"]),
        ("", []),
    ])
    func brokenProjectDoesNotHideTheOthers(_ text: String, _ parts: [String]) async throws {
        board.write("a/project.md", "---\nname: A\n---\n")
        board.write("a/a1.md", task("In A"))
        board.write("b/project.md", text)
        board.write("b/b1.md", task("In B"))
        board.write("b/b2.md", "No header\n")
        board.write("c/project.md", "---\nname: C\n---\n")
        board.write("c/c1.md", task("In C"))
        let snapshot = try await load()
        #expect(snapshot.projects.map(\.id) == ["a", "c"])
        #expect(snapshot.tasks.mapValues(\.title) == [key("a1", in: "a"): "In A", key("c1", in: "c"): "In C"])
        try #require(snapshot.problems.map(\.path) == ["b/project.md"])
        let message = snapshot.problems[0].message
        #expect(isReadable(message))
        #expect(parts.allSatisfy { message.contains($0) })
    }

    @Test("T01-27 A Central Folder that does not exist is created, and the board is empty")
    func createsTheCentralFolder() async throws {
        let disk = BoardDisk(root: board.root.appending(path: "new"))
        for _ in 1...2 {
            let snapshot = try await disk.load()
            #expect(snapshot.projects.isEmpty)
            #expect(snapshot.tasks.isEmpty)
            #expect(snapshot.attachments.isEmpty)
            #expect(snapshot.problems.isEmpty)
        }
        #expect(board.names(in: "") == ["new"])
        #expect(board.names(in: "new") == [])
    }

    @Test("T01-28 A Central Folder that is a file gives an error, and the file stays")
    func centralFolderIsAFile() async throws {
        board.write("board", "my text")
        let disk = BoardDisk(root: board.root.appending(path: "board"))
        let error = await #expect(throws: (any Error).self) { try await disk.load() }
        #expect(isReadable(try #require(error).localizedDescription))
        #expect(board.read("board") == "my text")
    }

    @Test("T01-28 A Central Folder without read permission gives an error, and loads when it has it again", arguments: [
        0o000, 0o300,
    ])
    func centralFolderCannotBeRead(_ permissions: Int) async throws {
        board.write("board/home/project.md", home)
        let disk = BoardDisk(root: board.root.appending(path: "board"))
        board.setPermissions(permissions, of: "board")
        defer { board.setPermissions(0o755, of: "board") }
        let error = await #expect(throws: (any Error).self) { try await disk.load() }
        #expect(isReadable(try #require(error).localizedDescription))
        board.setPermissions(0o755, of: "board")
        #expect(try await disk.load().projects.map(\.name) == ["Home"])
    }

    @Test("T01-31 Hidden files, other file types, AGENTS.md and CLAUDE.md are not Tasks and not problems")
    func otherFilesAreNotTasks() async throws {
        board.write("AGENTS.md", task("Agents"))
        board.write("CLAUDE.md", task("Claude"))
        board.write("loose.md", task("Loose"))
        board.write("home/project.md", home)
        board.write("home/a1.md", task("Good"))
        for name in [
            "AGENTS.md", "CLAUDE.md", ".hidden.md", ".md", ".DS_Store", "notes.txt", "photo.png", "md",
            "b2.md.tmp", "b2.md~", "b2.markdown", "drafts/c3.md", "drafts/project.md",
        ] {
            board.write("home/\(name)", task("Not a Task"))
        }
        let snapshot = try await load()
        #expect(snapshot.projects.map(\.id) == ["home"])
        #expect(snapshot.tasks.mapValues(\.title) == [key("a1"): "Good"])
        #expect(snapshot.problems == [])
    }

    @Test("A folder without project.md is not a Project")
    func folderWithoutProjectFileIsNoProject() async throws {
        board.write("notes/a1.md", task("Loose"))
        board.makeFolder("empty")
        let snapshot = try await load()
        #expect(snapshot.projects.isEmpty)
        #expect(snapshot.tasks.isEmpty)
        #expect(snapshot.problems == [])
    }

    @Test("T01-32 A symbolic link to a Task file is not a Task")
    func linkedTaskIsNotFollowed() async throws {
        board.write("outside/secret.md", task("Secret"))
        board.write("board/home/project.md", home)
        board.write("board/home/a1.md", task("Good"))
        board.link("board/home/b2.md", to: "outside/secret.md")
        board.link("board/home/c3.md", to: "board/home/a1.md")
        board.link("board/home/d4.md", to: "outside/missing.md")
        let snapshot = try await BoardDisk(root: board.root.appending(path: "board")).load()
        #expect(snapshot.tasks.mapValues(\.title) == [key("a1"): "Good"])
    }

    @Test("T01-32 A symbolic link to a Project folder is not a Project")
    func linkedProjectIsNotFollowed() async throws {
        board.write("outside/project.md", "---\nname: Outside\n---\n")
        board.write("outside/s1.md", task("Secret"))
        board.write("board/home/project.md", home)
        board.link("board/linked", to: "outside")
        board.link("board/loop", to: "board")
        let snapshot = try await BoardDisk(root: board.root.appending(path: "board")).load()
        #expect(snapshot.projects.map(\.id) == ["home"])
        #expect(snapshot.tasks.isEmpty)
    }

    @Test("T01-32 A symbolic link in the Attachments is not an Attachment", arguments: [
        "attachments", "attachments/a1", "attachments/a1/link.png",
    ])
    func linkedAttachmentIsNotFollowed(_ path: String) async throws {
        board.write("outside/a1/link.png", "secret")
        board.write("outside/secret.png", "secret")
        board.write("board/home/project.md", home)
        board.write("board/home/a1.md", task("Good"))
        let isFile = path.hasSuffix(".png")
        board.link("board/home/\(path)", to: isFile ? "outside/secret.png" : path.hasSuffix("a1") ? "outside/a1" : "outside")
        let snapshot = try await BoardDisk(root: board.root.appending(path: "board")).load()
        #expect(snapshot.tasks.count == 1)
        #expect(snapshot.attachments.values.allSatisfy { $0.isEmpty })
    }

    @Test("T01-33 Attachments without a Task make no Task")
    func attachmentsWithoutATask() async throws {
        board.write("home/project.md", home)
        board.write("home/a1.md", task("Good"))
        board.write("home/attachments/gone/x.png", "x")
        board.write("home/attachments/loose.png", "x")
        board.makeFolder("home/attachments/a1")
        let snapshot = try await load()
        #expect(snapshot.projects.map(\.id) == ["home"])
        #expect(snapshot.tasks.mapValues(\.title) == [key("a1"): "Good"])
        #expect(snapshot.attachments[key("a1")] ?? [] == [])
    }

    @Test("T01-33 A file with the name attachments does not stop the Tasks")
    func attachmentsIsAFile() async throws {
        board.write("home/project.md", home)
        board.write("home/a1.md", task("Good"))
        board.write("home/attachments", "x")
        let snapshot = try await load()
        #expect(snapshot.tasks.mapValues(\.title) == [key("a1"): "Good"])
        #expect(snapshot.attachments.values.allSatisfy { $0.isEmpty })
    }

    @Test("Each Task gets its own Attachments with a name, a link and a file that opens")
    func readsAttachments() async throws {
        board.write("home/project.md", home)
        board.write("home/a1.md", task("One"))
        board.write("home/b2.md", task("Two"))
        board.write("home/attachments/a1/x.png", "first")
        board.write("home/attachments/a1/notes.md", "second")
        board.write("home/attachments/b2/x.png", "third")
        let snapshot = try await load()
        let first = try #require(snapshot.attachments[key("a1")])
        let second = try #require(snapshot.attachments[key("b2")])
        #expect(Set(first.map(\.name)) == ["x.png", "notes.md"])
        #expect(first.count == 2)
        #expect(Set(first.map(\.link)) == ["attachments/a1/x.png", "attachments/a1/notes.md"])
        #expect(second.map(\.link) == ["attachments/b2/x.png"])
        let image = try #require(first.first { $0.name == "x.png" })
        #expect(try Data(contentsOf: image.url) == Data("first".utf8))
        #expect(try Data(contentsOf: second[0].url) == Data("third".utf8))
        #expect(snapshot.tasks.count == 2)
    }

    @Test("Projects are sorted by name, not by folder")
    func sortsProjectsByName() async throws {
        board.write("a/project.md", "---\nname: Work\n---\n")
        board.write("b/project.md", "---\nname: Garden\n---\n")
        board.write("c/project.md", "---\nname: Kitchen\n---\n")
        #expect(try await load().projects.map(\.name) == ["Garden", "Kitchen", "Work"])
    }

    @Test("T01-17 T01-38 A Task gets the first Status, keeps an unknown Status, and takes its ID from the file name")
    func fillsTheStatusAndTheID() async throws {
        board.write("home/project.md", "---\nname: Home\nstatuses:\n  - Ideas | pink\n  - Done | green | closed\n---\n")
        board.write("home/a1.md", task("No Status"))
        board.write("home/b2.md", "---\nid: zz\ntitle: Unknown\nstatus: Waiting\n---\n")
        let snapshot = try await load()
        #expect(snapshot.tasks.mapValues(\.status) == [key("a1"): "Ideas", key("b2"): "Waiting"])
        #expect(snapshot.tasks[key("b2")]?.id == "b2")
        #expect(snapshot.problems == [])
    }

    @Test("Bangla folder and file names load, also in the path of a problem")
    func loadsBanglaNames() async throws {
        board.write("ছক-বোর্ড/project.md", "---\nname: ছক বোর্ড\n---\n")
        board.write("ছক-বোর্ড/কাজ.md", task("বাংলা"))
        board.write("ছক-বোর্ড/ভুল.md", "No header\n")
        let snapshot = try await load()
        #expect(snapshot.projects.map(\.id) == ["ছক-বোর্ড"])
        #expect(snapshot.tasks.mapValues(\.title) == [key("কাজ", in: "ছক-বোর্ড"): "বাংলা"])
        #expect(snapshot.problems.map(\.path) == ["ছক-বোর্ড/ভুল.md"])
    }

    @Test("T01-41 Loading a full board changes no file")
    func loadingChangesNothing() async throws {
        board.write("AGENTS.md", "Rules\n")
        board.write(".gitignore", ".DS_Store\n")
        board.write("chhok-board/project.md", """
        ---
        name: Chhok Board
        icon: board
        repository: ~/Projects/chhok-board
        statuses:
          - To Do | red
          - In Progress | amber
          - Done | green | closed
        ---

        """)
        board.write("chhok-board/k7m2.md", """
        ---
        id: other
        title: Restore a task from the Trash
        status: To Do
        priority: High
        tags: [Files]
        due: 2026-12-25
        order: 1000
        owner: me
        checklist:
          - "[ ] Find the original folder"
          - No box
        ---

        Put the file back.
        ---
        ![The dropped card](attachments/k7m2/drop-bug.png)
        """)
        board.write("chhok-board/attachments/k7m2/drop-bug.png", Data([0x89, 0x50, 0x4E, 0x47, 0xFF]))
        board.write("chhok-board/attachments/gone/old.png", "x")
        board.write("chhok-board/w1n2.md", "\u{FEFF}---\r\ntitle: Windows\r\n---\r\n\r\nOne\r\nTwo")
        board.write("chhok-board/e1e1.md", "---\ntitle: Unknown\nstatus: Waiting\n---\n")
        board.write("chhok-board/c3d4.md", "---\ntitle: Bad\ndue: tomorrow\n---\n")
        board.write("chhok-board/x9x9.md", Data([0xFF, 0xFE, 0x00]))
        board.write("chhok-board/empty.md", "")
        board.write("chhok-board/.hidden.md", "x")
        board.link("chhok-board/l1l1.md", to: "chhok-board/k7m2.md")
        board.write("রান্না/project.md", "---\nname: রান্না\n---\n")
        board.write("রান্না/a1b2.md", task("ভাত"))
        board.write("broken/project.md", "---\nicon: pot\n---\n")
        board.write("notes/readme.txt", "x")
        board.makeFolder("empty")

        let before = board.items()
        let disk = BoardDisk(root: board.root)
        let first = try await disk.load()
        let second = try await disk.load()
        #expect(first.projects.count == 2)
        #expect(first.tasks.count == 4)
        #expect(first.problems.count == 5)
        #expect(first == second)
        let after = board.items()
        #expect(before.count > 20)
        #expect(Set(after.keys) == Set(before.keys))
        #expect(before.filter { after[$0.key] != $0.value }.keys.sorted() == [])
    }

    @Test("T01-27 A new Project is in the new Central Folder after the next load")
    func createsTheFolderAndAProject() async throws {
        let disk = BoardDisk(root: board.root.appending(path: "new"))
        #expect(try await disk.load().projects.isEmpty)
        let project = try await disk.createProject(named: "Home Server", icon: "server", repository: nil)
        #expect(project.id == "home-server")
        #expect(try await disk.load().projects == [project])
        #expect(board.names(in: "new/home-server") == ["project.md"])
    }

    @Test("A new Project keeps its name, icon and repository, and has the three default Statuses")
    func newProjectKeepsItsValues() async throws {
        let disk = BoardDisk(root: board.root)
        let project = try await disk.createProject(named: "Fix: ছক #1", icon: "pot", repository: "~/My Projects/a: b")
        #expect(project.name == "Fix: ছক #1")
        #expect(project.icon == "pot")
        #expect(project.repository == "~/My Projects/a: b")
        #expect(project.statuses.map(\.name) == ["To Do", "In Progress", "Done"])
        let snapshot = try await disk.load()
        #expect(snapshot.projects == [project])
        #expect(snapshot.problems == [])
        #expect(board.read("\(project.id)/project.md") == (try ProjectFile.encode(project, over: nil)))
    }

    @Test("T01-26 A new Project never uses the name of a folder that exists", arguments: [
        ("home", "Home", "home-2"),
        ("Home-Server", "Home Server", "home-server-2"),
        ("strasse", "Straße", "straße-2"),
        ("straße", "Strasse", "strasse-2"),
        ("STRA\u{1E9E}E", "Straße", "straße-2"),
        ("cafe\u{301}", "Caf\u{E9}", "café-2"),
    ])
    func newProjectNeverUsesAnExistingFolder(_ folder: String, _ name: String, _ expected: String) async throws {
        board.write("\(folder)/keep.txt", "mine")
        let project = try await BoardDisk(root: board.root).createProject(named: name, icon: "board", repository: nil)
        #expect(project.id == expected)
        #expect(project.name == name)
        #expect(board.names(in: folder) == ["keep.txt"])
        #expect(board.names(in: "").count == 2)
        #expect(try await load().projects == [project])
    }

    @Test("T01-26 A new Project never writes over a file or through a symbolic link")
    func newProjectNeverUsesAFileOrALink() async throws {
        board.write("board/home", "my text")
        board.link("board/home-2", to: "outside")
        board.link("board/home-3", to: "missing")
        board.makeFolder("outside")
        let disk = BoardDisk(root: board.root.appending(path: "board"))
        let project = try await disk.createProject(named: "Home", icon: "board", repository: nil)
        #expect(project.id == "home-4")
        #expect(board.read("board/home") == "my text")
        #expect(board.names(in: "outside") == [])
        #expect(board.names(in: "") == ["board", "outside"])
        #expect(try await disk.load().projects == [project])
    }

    @Test("T01-26 Projects with one name that are made at the same time get different folders")
    func projectsMadeAtTheSameTime() async throws {
        let root = board.root
        let ids = try await withThrowingTaskGroup(of: String.self) { group in
            for index in 0..<20 {
                group.addTask {
                    try await BoardDisk(root: root).createProject(
                        named: "Home", icon: "board", repository: "~/\(index)"
                    ).id
                }
            }
            return try await group.reduce(into: Set<String>()) { $0.insert($1) }
        }
        #expect(ids.count == 20)
        let projects = try await load().projects
        #expect(Set(projects.map(\.id)) == ids)
        #expect(Set(projects.map(\.repository)).count == 20)
    }

    @Test("T01-97 A Task file with capitals in the extension is a Task")
    func readsCapitalsInTheExtension() async throws {
        board.write("home/project.md", home)
        board.write("home/UP.MD", task("Up"))
        board.write("home/b2.Md", task("Mixed"))
        let snapshot = try await load()
        #expect(snapshot.tasks.mapValues(\.title) == [key("UP"): "Up", key("b2"): "Mixed"])
        #expect(snapshot.problems == [])
    }

    @Test("T01-98 Special files with other capitals are not Tasks and not problems")
    func specialFilesWithOtherCapitals() async throws {
        board.write("home/Project.md", home)
        board.write("home/agents.md", "Rules\n")
        board.write("home/claude.md", task("Claude"))
        board.write("work/PROJECT.MD", "---\nname: Work\n---\n")
        board.write("work/Agents.MD", task("Agents"))
        board.write("work/Claude.md", "Rules\n")
        let snapshot = try await load()
        #expect(snapshot.projects.map(\.name) == ["Home", "Work"])
        #expect(snapshot.tasks.isEmpty)
        #expect(snapshot.problems == [])
    }

    @Test("T01-99 A Task gets the Attachments of a folder with other capitals", arguments: [
        ("K7", "k7"), ("k7", "K7"),
    ])
    func attachmentsFolderWithOtherCapitals(_ id: String, _ folder: String) async throws {
        board.write("home/project.md", home)
        board.write("home/\(id).md", task("One"))
        board.write("home/attachments/\(folder)/x.png", "image")
        let snapshot = try await load()
        #expect(snapshot.tasks.keys.map(\.id) == [id])
        #expect(Array(snapshot.attachments.filter { !$0.value.isEmpty }.keys) == [key(id)])
        let image = try #require(snapshot.attachments[key(id)]?.first)
        #expect(image.name == "x.png")
        #expect(try Data(contentsOf: image.url) == Data("image".utf8))
        #expect(board.read("home/\(image.link)") == "image")
    }

    @Test("T01-100 Only the last extension of a Task file goes away")
    func keepsSpacesAndDotsInTheID() async throws {
        board.write("home/project.md", home)
        for id in ["my plan", "v1.2 plan", "notes.md"] {
            board.write("home/\(id).md", task("Plan"))
        }
        let snapshot = try await load()
        #expect(Set(snapshot.tasks.keys) == [key("my plan"), key("v1.2 plan"), key("notes.md")])
        #expect(snapshot.tasks.allSatisfy { $0.key.id == $0.value.id })
        #expect(snapshot.problems == [])
    }

    @Test("T01-101 A folder with the name of a Task file is not a Task and not a problem")
    func folderWithTheNameOfATaskFile() async throws {
        board.write("home/project.md", home)
        board.write("home/a1.md", task("Good"))
        board.write("home/x.md/b2.md", task("Inside"))
        let snapshot = try await load()
        #expect(snapshot.tasks.mapValues(\.title) == [key("a1"): "Good"])
        #expect(snapshot.problems == [])
    }

    @Test("T01-102 Each linked Task file is one problem")
    func linkedTaskIsAProblem() async throws {
        board.write("outside/secret.md", task("Secret"))
        board.write("board/home/project.md", home)
        board.write("board/home/a1.md", task("Good"))
        board.write("board/home/AGENTS.md", "Rules\n")
        board.link("board/home/CLAUDE.md", to: "board/home/AGENTS.md")
        board.link("board/home/.hidden.md", to: "outside/secret.md")
        board.link("board/home/b2.md", to: "outside/secret.md")
        board.link("board/home/c3.md", to: "outside/missing.md")
        let snapshot = try await BoardDisk(root: board.root.appending(path: "board")).load()
        #expect(snapshot.tasks.mapValues(\.title) == [key("a1"): "Good"])
        #expect(snapshot.problems.map(\.path) == ["home/b2.md", "home/c3.md"])
        #expect(snapshot.problems.allSatisfy { isReadable($0.message) })
    }

    @Test("T01-102 A linked project.md is one problem, and its folder is not a Project", arguments: [
        "outside/project.md", "outside/missing.md",
    ])
    func linkedProjectFileIsAProblem(_ target: String) async throws {
        board.write("outside/project.md", "---\nname: Outside\n---\n")
        board.write("board/home/project.md", home)
        board.write("board/other/a1.md", task("Good"))
        board.write("board/other/b2.md", "No header\n")
        board.link("board/other/project.md", to: target)
        let snapshot = try await BoardDisk(root: board.root.appending(path: "board")).load()
        #expect(snapshot.projects.map(\.id) == ["home"])
        #expect(snapshot.tasks.isEmpty)
        #expect(snapshot.problems.map(\.path) == ["other/project.md"])
        #expect(snapshot.problems.allSatisfy { isReadable($0.message) })
    }

    @Test("T01-103 A Central Folder that is a symbolic link to a folder loads")
    func centralFolderIsALink() async throws {
        board.write("disk/home/project.md", home)
        board.write("disk/home/a1.md", task("Good"))
        board.write("disk/home/b2.md", "No header\n")
        board.write("disk/home/attachments/a1/x.png", "image")
        board.link("board", to: "disk")
        let before = board.items()
        let snapshot = try await BoardDisk(root: board.root.appending(path: "board")).load()
        #expect(snapshot.projects.map(\.name) == ["Home"])
        #expect(snapshot.tasks.mapValues(\.title) == [key("a1"): "Good"])
        #expect(snapshot.problems.map(\.path) == ["home/b2.md"])
        let image = try #require(snapshot.attachments[key("a1")]?.first)
        #expect(try Data(contentsOf: image.url) == Data("image".utf8))
        #expect(board.items() == before)
    }

    @Test("T01-104 A Central Folder that is a link to a missing folder gives an error, and nothing is created")
    func centralFolderIsABrokenLink() async throws {
        board.link("board", to: "missing")
        let before = board.items()
        let disk = BoardDisk(root: board.root.appending(path: "board"))
        let error = await #expect(throws: (any Error).self) { try await disk.load() }
        #expect(isReadable(try #require(error).localizedDescription))
        #expect(board.items() == before)
    }

    @Test("T01-105 A Project folder without read permission is one problem", arguments: [0o000, 0o300])
    func projectFolderCannotBeRead(_ permissions: Int) async throws {
        board.write("home/project.md", home)
        board.write("home/a1.md", task("Good"))
        board.write("locked/project.md", "---\nname: Locked\n---\n")
        board.write("locked/b2.md", task("Locked"))
        board.write("work/project.md", "---\nname: Work\n---\n")
        board.setPermissions(permissions, of: "locked")
        defer { board.setPermissions(0o755, of: "locked") }
        let snapshot = try await load()
        #expect(snapshot.projects.map(\.id).filter { $0 != "locked" } == ["home", "work"])
        #expect(snapshot.tasks.mapValues(\.title) == [key("a1"): "Good"])
        #expect(snapshot.problems.map(\.path) == ["locked"])
        #expect(snapshot.problems.allSatisfy { isReadable($0.message) })
    }

    @Test("T01-106 A Task file without read permission is one problem, and the other Tasks load")
    func taskFileCannotBeRead() async throws {
        board.write("home/project.md", home)
        board.write("home/a1.md", task("First"))
        board.write("home/b2.md", task("Locked"))
        board.write("home/c3.md", task("Last"))
        board.setPermissions(0o000, of: "home/b2.md")
        defer { board.setPermissions(0o644, of: "home/b2.md") }
        let snapshot = try await load()
        #expect(snapshot.tasks.mapValues(\.title) == [key("a1"): "First", key("c3"): "Last"])
        #expect(snapshot.problems.map(\.path) == ["home/b2.md"])
        #expect(snapshot.problems.allSatisfy { isReadable($0.message) })
    }

    @Test("T01-106 Attachments without read permission are one problem, and all Tasks load")
    func attachmentsCannotBeRead() async throws {
        board.write("home/project.md", home)
        board.write("home/a1.md", task("First"))
        board.write("home/b2.md", task("Second"))
        board.write("home/attachments/a1/x.png", "x")
        board.write("home/attachments/b2/y.png", "y")
        board.setPermissions(0o000, of: "home/attachments/a1")
        defer { board.setPermissions(0o755, of: "home/attachments/a1") }
        let snapshot = try await load()
        #expect(snapshot.tasks.mapValues(\.title) == [key("a1"): "First", key("b2"): "Second"])
        #expect(snapshot.attachments[key("a1")] ?? [] == [])
        #expect(snapshot.attachments[key("b2")]?.map(\.name) == ["y.png"])
        #expect(snapshot.problems.map(\.path) == ["home/attachments/a1"])
        #expect(snapshot.problems.allSatisfy { isReadable($0.message) })
    }

    @Test("T01-107 Hidden files and folders are not Attachments")
    func hiddenFilesAndFoldersAreNotAttachments() async throws {
        board.write("home/project.md", home)
        board.write("home/a1.md", task("Good"))
        for path in ["x.png", ".DS_Store", ".hidden.png", "folder/y.png", ".folder/z.png"] {
            board.write("home/attachments/a1/\(path)", "x")
        }
        let snapshot = try await load()
        #expect(snapshot.attachments[key("a1")]?.map(\.name) == ["x.png"])
        #expect(snapshot.problems == [])
    }

    @Test("T01-108 Attachments are sorted as in Finder")
    func sortsAttachments() async throws {
        board.write("home/project.md", home)
        board.write("home/a1.md", task("Good"))
        for name in ["x10.png", "b.png", "x9.png", "C.png", "a.png"] {
            board.write("home/attachments/a1/\(name)", "x")
        }
        let names = try await load().attachments[key("a1")]?.map(\.name)
        #expect(names == ["a.png", "b.png", "C.png", "x9.png", "x10.png"])
    }

    @Test("T01-109 Projects are sorted as in Finder, and equal names by folder")
    func sortsProjectsAsInFinder() async throws {
        for (folder, name) in [("a", "Work 10"), ("b", "Work 9"), ("c", "Banana"), ("d", "apple")] {
            board.write("\(folder)/project.md", "---\nname: \(name)\n---\n")
        }
        let equal = ["h", "e", "k", "g", "j", "f", "l", "i"]
        for folder in equal {
            board.write("\(folder)/project.md", "---\nname: Garden\n---\n")
        }
        #expect(try await load().projects.map(\.id) == ["d", "c"] + equal.sorted() + ["b", "a"])
    }

    @Test("T01-110 Problems are sorted by path")
    func sortsProblems() async throws {
        board.write("a/project.md", "---\nname: Zebra\n---\n")
        board.write("a/b2.md", "No header\n")
        board.write("a/a1.md", "No header\n")
        board.write("a/z9.md", task("Good"))
        board.write("a/attachments/z9/x.png", "x")
        board.write("b/project.md", "No header\n")
        board.write("c/project.md", "---\nname: Apple\n---\n")
        board.write("c/d4.md", "No header\n")
        board.write("c/c3.md", "No header\n")
        board.setPermissions(0o000, of: "a/attachments/z9")
        defer { board.setPermissions(0o755, of: "a/attachments/z9") }
        #expect(try await load().problems.map(\.path) == [
            "a/a1.md", "a/attachments/z9", "a/b2.md", "b/project.md", "c/c3.md", "c/d4.md",
        ])
    }

    @Test("T01-111 The link of an Attachment works in Markdown", arguments: [
        ("a1", "a b (1).png", "attachments/a1/a%20b%20%281%29.png"),
        ("a1", "100% #1.png", "attachments/a1/100%25%20%231.png"),
        ("a1", "a%20b.png", "attachments/a1/a%2520b.png"),
        ("a1", "ছবি.png", "attachments/a1/ছবি.png"),
        ("a1", "ছবি (১).png", "attachments/a1/ছবি%20%28১%29.png"),
        ("my plan (2)", "x.png", "attachments/my%20plan%20%282%29/x.png"),
        ("কাজ", "x.png", "attachments/কাজ/x.png"),
    ])
    func linkIsEncoded(_ id: String, _ name: String, _ link: String) async throws {
        board.write("home/project.md", home)
        board.write("home/\(id).md", task("Good"))
        board.write("home/attachments/\(id)/\(name)", "image")
        let attachments = try #require(try await load().attachments[key(id)])
        #expect(attachments.map(\.name) == [name])
        #expect(attachments.map(\.link) == [link])
        #expect(attachments.first?.link.removingPercentEncoding == "attachments/\(id)/\(name)")
        #expect(try attachments.map { try Data(contentsOf: $0.url) } == [Data("image".utf8)])
    }

    @Test("T01-112 Loading creates all missing folders above the Central Folder")
    func createsMissingParents() async throws {
        let snapshot = try await BoardDisk(root: board.root.appending(path: "one/two/board")).load()
        #expect(snapshot.projects.isEmpty)
        #expect(snapshot.problems == [])
        #expect(board.names(in: "one/two") == ["board"])
    }

    @Test("T01-113 A new Project before the first load creates the Central Folder")
    func createsAProjectBeforeTheFirstLoad() async throws {
        let disk = BoardDisk(root: board.root.appending(path: "new"))
        let project = try await disk.createProject(named: "Home", icon: "home", repository: nil)
        #expect(project.id == "home")
        #expect(try await disk.load().projects == [project])
    }

    @Test("T01-114 A new Project without a name gives an error, and nothing is created", arguments: [
        "", "   ", " \t\n",
    ])
    func newProjectNeedsAName(_ name: String) async throws {
        board.write("home/project.md", home)
        let before = board.items()
        let disk = BoardDisk(root: board.root)
        let error = await #expect(throws: (any Error).self) {
            try await disk.createProject(named: name, icon: "board", repository: nil)
        }
        #expect(isReadable(try #require(error).localizedDescription))
        #expect(board.items() == before)
    }

    @Test("T01-115 A hidden folder is not a Project and not a problem")
    func hiddenFolderIsNoProject() async throws {
        board.write("home/project.md", home)
        board.write(".old/project.md", "---\nname: Old\n---\n")
        board.write(".old/a1.md", task("Old"))
        board.write(".git/project.md", "No header\n")
        let snapshot = try await load()
        #expect(snapshot.projects.map(\.id) == ["home"])
        #expect(snapshot.tasks.isEmpty)
        #expect(snapshot.problems == [])
    }
}
