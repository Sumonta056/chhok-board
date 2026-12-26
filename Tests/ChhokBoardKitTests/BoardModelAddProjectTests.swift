import ChhokBoardKit
import Foundation
import Testing

@MainActor
@Suite(.mainActorLimit) struct BoardModelAddProjectTests {
    private let board = TemporaryBoard()

    private func started(at path: String = "") async throws -> BoardModel {
        let root = path.isEmpty ? board.root : board.root.appending(path: path)
        let model = BoardModel(disk: BoardDisk(root: root))
        await model.start()
        try #require(model.loadError == nil)
        return model
    }

    private func savedRepository(for folder: String?) async throws -> String? {
        let model = try await started()
        await model.addProject(named: "Code", icon: "board", repository: folder)
        try #require(model.actionError == nil)
        let shown = try #require(model.projects.first)
        let restarted = try #require(try await started().projects.first)
        #expect(shown == restarted)
        return restarted.repository
    }

    @Test("T03-11 Two Projects with one name get two folders, and the second one is open")
    func twoProjectsWithOneName() async throws {
        let model = try await started()
        await model.addProject(named: "Home", icon: "home", repository: nil)
        #expect(model.page == .project("home"))
        let first = board.read("home/project.md")

        await model.addProject(named: "Home", icon: "pot", repository: nil)
        #expect(model.actionError == nil)
        #expect(model.page == .project("home-2"))
        #expect(model.projects.map(\.id) == ["home", "home-2"])
        #expect(model.projects.map(\.name) == ["Home", "Home"])
        #expect(model.projects.map(\.icon) == ["home", "pot"])
        #expect(board.names(in: "") == guideFiles + ["home", "home-2"])
        #expect(board.read("home/project.md") == first)
    }

    @Test("T03-11 A Project with the name of a folder that came after the start gets a different folder")
    func folderThatCameAfterTheStart() async throws {
        let model = try await started()
        let text = "---\nname: Home\nicon: server\n---\n"
        board.write("home/project.md", text)
        await model.addProject(named: "Home", icon: "pot", repository: nil)
        #expect(model.actionError == nil)
        #expect(model.page == .project("home-2"))
        #expect(model.projects.first { $0.id == "home-2" }?.icon == "pot")
        #expect(board.read("home/project.md") == text)
    }

    @Test("T03-11 Two Projects with one name that are added at the same moment both show")
    func addedAtTheSameMoment() async throws {
        let model = try await started()
        async let first: Void = model.addProject(named: "Home", icon: "home", repository: nil)
        async let second: Void = model.addProject(named: "Home", icon: "pot", repository: nil)
        _ = await (first, second)
        #expect(model.actionError == nil)
        #expect(Set(model.projects.map(\.id)) == ["home", "home-2"])
        #expect(Set(model.projects.map(\.icon)) == ["home", "pot"])
        #expect(model.projects.count == 2)
        #expect([.project("home"), .project("home-2")].contains(model.page))
    }

    @Test("T03-12 A name with path signs makes a safe folder inside the Central Folder", arguments: [
        ("../x", "x"), (".hidden", "hidden"), ("!!! ???", "project"), ("..", "project"), ("/", "project"),
        ("/tmp/x", "tmp-x"), ("a/../../b", "a-b"), ("~", "project"),
    ])
    func nameWithPathSigns(_ name: String, _ folder: String) async throws {
        let model = try await started(at: "board")
        await model.addProject(named: name, icon: "board", repository: nil)
        #expect(model.actionError == nil)
        #expect(model.page == .project(folder))
        #expect(model.projects.map(\.id) == [folder])
        #expect(model.projects.map(\.name) == [name])
        #expect(board.names(in: "") == ["board"])
        #expect(board.names(in: "board") == guideFiles + [folder])
        #expect(board.names(in: "board/\(folder)") == ["project.md"])
    }

    @Test("T03-13 A linked folder in the home folder is saved with ~ and leads to the same folder", arguments: [
        "Projects/recipes", "My Projects/recipe notes", "Projects/ছক: #1", "Projects/~old",
    ])
    func linkedFolderInTheHomeFolder(_ path: String) async throws {
        let folder = "\(NSHomeDirectory())/\(path)"
        let saved = try #require(try await savedRepository(for: folder))
        #expect(saved == "~/\(path)")
        #expect((saved as NSString).expandingTildeInPath == folder)
        #expect(!board.read("code/project.md").contains(NSHomeDirectory()))
    }

    @Test("T03-13 The home folder is saved as ~ and is read as text")
    func linkedHomeFolder() async throws {
        #expect(try await savedRepository(for: NSHomeDirectory()) == "~")
    }

    @Test("T03-13 A linked folder outside the home folder keeps its full path", arguments: [
        "/Volumes/Work Disk/code", "\(NSHomeDirectory())-other/code", "\(NSHomeDirectory())-other",
        "/Volumes/Backup\(NSHomeDirectory())/code",
    ])
    func linkedFolderOutsideTheHomeFolder(_ folder: String) async throws {
        #expect(try await savedRepository(for: folder) == folder)
    }

    @Test("T03-13 A linked folder that has ~ already stays the same")
    func linkedFolderWithATilde() async throws {
        #expect(try await savedRepository(for: "~/My Projects/code") == "~/My Projects/code")
    }

    @Test("T03-13 A Project without a linked folder has no repository in its file")
    func noLinkedFolder() async throws {
        #expect(try await savedRepository(for: nil) == nil)
        #expect(!board.read("code/project.md").contains("repository"))
    }

    @Test("T03-14 The first Project is open and has its icon and the default Statuses")
    func firstProjectIsOpen() async throws {
        let model = try await started(at: "new")
        #expect(model.page == .all)
        await model.addProject(named: "Recipe Notes", icon: "pot", repository: nil)
        #expect(model.actionError == nil)
        #expect(model.page == .project("recipe-notes"))

        let project = try #require(model.projects.first)
        #expect(project.name == "Recipe Notes")
        #expect(project.icon == "pot")
        #expect(project.repository == nil)
        #expect(project.statuses.map(\.name) == ["To Do", "In Progress", "Done"])
        #expect(project.statuses.map(\.color) == [.blue, .amber, .green])
        #expect(project.statuses.map(\.closed) == [false, false, true])
        #expect(model.columns(of: "recipe-notes").map(\.tasks.count) == [0, 0, 0])
        #expect(try await started(at: "new").projects == [project])
    }

    @Test("T03-14 A new Project opens at its place in the sidebar, and the other Project keeps its Tasks")
    func newProjectBesideAnother() async throws {
        let model = try await makeModel(board)
        let before = board.items().filter { $0.key.hasPrefix("home") }
        await model.addProject(named: "Apple", icon: "board", repository: nil)
        #expect(model.page == .project("apple"))
        #expect(model.projects.map(\.id) == ["apple", "home"])
        #expect(model.columns(of: "home").map { $0.tasks.map(\.id) } == [["t1", "t2", "t3"], [], []])
        #expect(board.items().filter { $0.key.hasPrefix("home") } == before)
        #expect(try await started().projects == model.projects)
    }

    @Test("T03-14 A name with only spaces adds no Project and keeps the page", arguments: [
        "", "   ", " \t\n", "\u{85}\u{2028} \u{2029}",
    ])
    func nameWithOnlySpaces(_ name: String) async throws {
        let model = try await makeModel(board)
        let before = board.items()
        await model.addProject(named: name, icon: "board", repository: nil)
        #expect(model.projects.map(\.id) == ["home"])
        #expect(model.page == .project("home"))
        #expect(model.actionError == nil)
        #expect(model.loadError == nil)
        #expect(board.items() == before)
    }

    @Test("T03-14 A Project that cannot be saved gives an error and keeps the page, and the next one clears the error")
    func projectThatCannotBeSaved() async throws {
        board.write("board/home/project.md", "---\nname: Home\n---\n")
        board.write("board/work/project.md", "---\nname: Work\n---\n")
        let model = try await started(at: "board")
        #expect(model.actionError == nil)
        model.page = .project("work")

        board.setPermissions(0o500, of: "board")
        defer { board.setPermissions(0o755, of: "board") }
        await model.addProject(named: "Recipe Notes", icon: "pot", repository: nil)
        let message = try #require(model.actionError)
        #expect(!message.isEmpty)
        #expect(!message.contains("DiskError"))
        #expect(!message.contains("be completed"))
        #expect(model.loadError == nil)
        #expect(model.page == .project("work"))
        #expect(model.projects.map(\.id) == ["home", "work"])
        #expect(board.names(in: "board") == guideFiles + ["home", "work"])

        board.setPermissions(0o755, of: "board")
        await model.addProject(named: "Recipe Notes", icon: "pot", repository: nil)
        #expect(model.actionError == nil)
        #expect(model.page == .project("recipe-notes"))
        #expect(model.projects.map(\.id) == ["home", "recipe-notes", "work"])
    }

    @Test("T03-27 A name is saved in one line without spaces at the ends", arguments: [
        ("  Recipe Notes ", "Recipe Notes"), ("\tRecipe Notes\n", "Recipe Notes"),
        ("Recipe\nNotes", "Recipe Notes"), ("Recipe \r\n\r\n Notes", "Recipe Notes"),
        ("Recipe\u{2028}\u{2029}\u{85}Notes", "Recipe Notes"), ("\u{85}Recipe Notes\u{2028}", "Recipe Notes"),
        ("Recipe  Notes", "Recipe  Notes"),
    ])
    func nameInOneLine(_ name: String, _ expected: String) async throws {
        let model = try await started()
        await model.addProject(named: name, icon: "pot", repository: nil)
        #expect(model.actionError == nil)
        #expect(model.page == .project("recipe-notes"))
        #expect(model.projects.map(\.name) == [expected])
        #expect(try await started().projects.map(\.name) == [expected])
    }

    @Test("T03-28 A linked folder is saved without the slash at its end", arguments: [
        ("\(NSHomeDirectory())/My Projects/code/", "~/My Projects/code"), ("\(NSHomeDirectory())/", "~"),
        ("~/code/", "~/code"), ("/Volumes/Work Disk/code/", "/Volumes/Work Disk/code"), ("/", "/"),
    ])
    func linkedFolderWithASlashAtTheEnd(_ folder: String, _ expected: String) async throws {
        #expect(try await savedRepository(for: folder) == expected)
    }

    @Test("T03-28 An empty text is no linked folder")
    func emptyLinkedFolder() async throws {
        #expect(try await savedRepository(for: "") == nil)
        #expect(!board.read("code/project.md").contains("repository"))
    }

    @Test("T03-29 A new Project shows and is open while another folder or file cannot be read", arguments: [
        "work", "work/project.md", "work/a1.md",
    ])
    func anotherItemCannotBeRead(_ locked: String) async throws {
        board.write("work/project.md", "---\nname: Work\n---\n")
        board.write("work/a1.md", "---\ntitle: A\n---\n")
        let model = try await started()
        board.setPermissions(0o000, of: locked)
        defer { board.setPermissions(0o755, of: locked) }

        await model.addProject(named: "Recipe Notes", icon: "pot", repository: nil)
        #expect(model.actionError == nil)
        #expect(model.loadError == nil)
        #expect(model.page == .project("recipe-notes"))
        #expect(model.projects.filter { $0.name == "Recipe Notes" }.map(\.id) == ["recipe-notes"])
        #expect(board.names(in: "") == guideFiles + ["recipe-notes", "work"])

        await model.reload()
        #expect(model.page == .project("recipe-notes"))
        #expect(model.problems.map(\.path) == [locked])
    }

    @Test("T03-34 A new Project after a load error shows all other Projects and their Tasks again", arguments: [
        true, false,
    ])
    func newProjectAfterALoadError(_ isLocked: Bool) async throws {
        let folder = board.root.appending(path: "board")
        if isLocked { board.makeFolder("board") } else { board.write("board", "A file") }
        if isLocked { board.setPermissions(0o000, of: "board") }
        defer { if isLocked { board.setPermissions(0o755, of: "board") } }
        let model = BoardModel(disk: BoardDisk(root: folder))
        await model.start()
        try #require(model.loadError != nil)
        try #require(model.projects.isEmpty)

        if isLocked { board.setPermissions(0o755, of: "board") } else { try FileManager.default.removeItem(at: folder) }
        board.write("board/home/project.md", "---\nname: Home\n---\n")
        board.write("board/home/t1.md", "---\ntitle: Old\nstatus: To Do\n---\n")
        board.write("board/work/project.md", "---\nname: Work\n---\n")
        await model.addProject(named: "Recipe Notes", icon: "pot", repository: nil)
        #expect(model.actionError == nil)
        #expect(model.loadError == nil)
        #expect(model.projects.map(\.id) == ["home", "recipe-notes", "work"])
        #expect(model.columns(of: "home").map { $0.tasks.map(\.title) } == [["Old"], [], []])
        #expect(model.page == .project("recipe-notes"))
    }
}
