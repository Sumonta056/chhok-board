@testable import ChhokBoardKit
import Foundation
import Testing

private let signs = [
    "\u{A0}", "\u{3000}", "\u{2003}", "\u{202F}", "\u{200B}", "\u{200C}", "\u{200D}", "\u{200E}", "\u{2060}", "\u{FEFF}",
    "\u{AD}",
]

private let emptyNames = signs + [" \u{A0}\u{200B}\t", "\u{200B} \u{3000}"]

private let namesWithSigns = [
    "ক\u{200D}ষ", "র\u{200C}্যাব", "👩\u{200D}👩\u{200D}👧", "❤\u{FE0F}", "In\u{A0}Review", "A\u{200B}B", "A\u{3000}B",
]

@Suite struct ProjectNameTests {
    private let board = TemporaryBoard()
    private let text = "---\nname: Home\nstatuses:\n  - To Do | blue\n  - Done | green | closed\n---\n"

    private var disk: BoardDisk { BoardDisk(root: board.root) }

    private func expectRefusal(_ error: StatusError, _ change: (inout BoardProject) throws -> Void) {
        let project = BoardProject(id: "home", name: "Home")
        var changed = project
        #expect(throws: error) { try change(&changed) }
        #expect(changed == project)
    }

    private func loadProject() async throws -> BoardProject {
        let snapshot = try await disk.load()
        #expect(snapshot.problems == [])
        return try #require(snapshot.projects.first)
    }

    @Test("T09-46 A Status name that only looks empty is an empty name", arguments: emptyNames)
    func statusNameThatLooksEmpty(_ name: String) {
        expectRefusal(.emptyName) { try $0.addStatus(name) }
        expectRefusal(.emptyName) { try $0.renameStatus("To Do", to: name) }
    }

    @Test("T09-46 A Status name with such a sign at an end is equal to the name without it", arguments: signs)
    func statusNameThatLooksEqual(_ sign: String) throws {
        for name in ["Done\(sign)", "\(sign)Done", " \(sign) done \(sign) "] {
            expectRefusal(.duplicateName) { try $0.addStatus(name) }
            expectRefusal(.duplicateName) { try $0.renameStatus("To Do", to: name) }
        }
        var project = BoardProject(id: "home", name: "Home")
        try project.addStatus("\(sign)Next\(sign)")
        try project.renameStatus("To Do", to: "Ideas\(sign)")
        #expect(project.statuses.map(\.name) == ["Ideas", "In Progress", "Next", "Done"])
    }

    @Test("T09-46 A name is equal to the name with such a sign that an Agent wrote", arguments: signs)
    func nameOfAnAgentThatLooksEqual(_ sign: String) throws {
        var project = try ProjectFile.decode(text.replacingOccurrences(of: "- Done", with: "- Done\(sign)"), id: "home")
        #expect(throws: StatusError.duplicateName) { try project.addStatus("Done") }
        #expect(throws: StatusError.duplicateName) { try project.renameStatus("To Do", to: "done") }
        try project.renameStatus("Done\(sign)", to: "Done")
        #expect(project.statuses.map(\.name) == ["To Do", "Done"])
    }

    @Test("T09-46 A sign inside a Status name stays on disk", arguments: namesWithSigns)
    func signInsideAStatusName(_ name: String) async throws {
        board.write("home/project.md", text)
        board.write("home/a1.md", "---\ntitle: One\nstatus: To Do\n---\n")
        try await disk.renameStatus("To Do", to: name, in: "home")
        let saved = try #require(try await loadProject().statuses.first?.name)
        #expect(Array(saved.unicodeScalars) == Array(name.unicodeScalars))
        let task = try #require(try await disk.load().tasks.values.first)
        #expect(Array(task.status.unicodeScalars) == Array(name.unicodeScalars))

        var project = BoardProject(id: "home", name: "Home")
        try project.addStatus(name)
        #expect(project.status(named: name) != nil)
    }

    @Test("T09-46 A Project name that only looks empty is an error, and no file changes", arguments: emptyNames)
    func projectNameThatLooksEmpty(_ name: String) async throws {
        board.write("home/project.md", text)
        var project = try await loadProject()
        project.name = name
        let changed = project
        let before = board.items()
        await #expect(throws: (any Error).self) { try await disk.save(changed) }
        await #expect(throws: (any Error).self) {
            try await disk.createProject(named: name, icon: "home", repository: nil)
        }
        #expect(board.items() == before)
    }

    @Test("T09-46 Such a sign at an end of a Project name goes away, and a sign inside stays", arguments: signs)
    func signInAProjectName(_ sign: String) async throws {
        board.write("home/project.md", text)
        var project = try await loadProject()
        project.name = "\(sign)My\(sign)House\(sign)"
        try await disk.save(project)
        let expected = Array("My\(sign)House".unicodeScalars)
        #expect(Array(try await loadProject().name.unicodeScalars) == expected)
        let created = try await disk.createProject(named: project.name, icon: "home", repository: nil)
        #expect(Array(created.name.unicodeScalars) == expected)
    }

    @Test("T09-46 Names that an Agent wrote with such signs load, and stay when a different field changes",
          arguments: ["\u{200B}", "\u{2060}", "\u{FEFF}"])
    func namesOfAnAgentStay(_ sign: String) async throws {
        let odd = "---\nname: \(sign)Home\(sign)\nstatuses:\n  - \(sign) | blue\n  - Done | green | closed\n  - Done\(sign) | teal\n---\n"
        board.write("home/project.md", odd)
        board.write("home/a1.md", "---\ntitle: One\nstatus: Done\(sign)\n---\n")
        var project = try await loadProject()
        #expect(Array(project.name.unicodeScalars) == Array("\(sign)Home\(sign)".unicodeScalars))
        #expect(project.statuses.map { Array($0.name.unicodeScalars) } == [sign, "Done", "Done\(sign)"].map { Array($0.unicodeScalars) })
        #expect(try await disk.load().tasks.values.first?.status == project.statuses[2].name)

        project.icon = "server"
        try await disk.save(project)
        #expect(board.read("home/project.md") == odd.replacingOccurrences(of: "  - Done\(sign) | teal\n---", with: "  - Done\(sign) | teal\nicon: server\n---"))
        project.setColor(.pink, for: "Done")
        try await disk.save(project)
        #expect(try await loadProject() == project)
    }
}
