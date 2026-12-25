@testable import ChhokBoardKit
import Foundation
import Testing

private let signs = ["\u{FE0F}", "\u{E0020}", "\u{E007F}", "\u{2800}", "\u{7}", "\u{1B}", "\u{7F}", "\u{FE0F}\u{E0020} \u{2800}\u{7}"]

private let england = "🏴\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}"

private let emoji = [
    "❤\u{FE0F}", "Love ❤\u{FE0F}", "❤\u{FE0F} Love", "👩\u{200D}👩\u{200D}👧", "Family 👩\u{200D}👩\u{200D}👧", "👩\u{200D}❤\u{FE0F}\u{200D}👩",
    "1\u{FE0F}\u{20E3}", "Step #\u{FE0F}\u{20E3}", england, "Team \(england)", "\(england) Team",
]

@Suite struct HiddenSignsTests {
    private let board = TemporaryBoard()
    private let text = "---\nname: Home\nstatuses:\n  - To Do | blue\n  - Done | green | closed\n---\n"

    private var disk: BoardDisk { BoardDisk(root: board.root) }

    private func scalars(_ text: String) -> [Unicode.Scalar] {
        Array(text.unicodeScalars)
    }

    private func loadProject() async throws -> BoardProject {
        let snapshot = try await disk.load()
        #expect(snapshot.problems == [])
        return try #require(snapshot.projects.first { $0.id == "home" })
    }

    private func expectRefusal(_ error: StatusError, _ name: String) {
        let project = BoardProject(id: "home", name: "Home")
        var changed = project
        #expect(throws: error) { try changed.addStatus(name) }
        #expect(throws: error) { try changed.renameStatus("To Do", to: name) }
        #expect(changed == project)
    }

    @Test("T09-52 A name of only signs that do not show is an empty name", arguments: signs)
    func onlySigns(_ sign: String) async throws {
        expectRefusal(.emptyName, sign)
        expectRefusal(.emptyName, " \(sign)\u{200B}")

        board.write("home/project.md", text)
        var project = try await loadProject()
        project.name = sign
        let changed = project
        let before = board.items()
        await #expect(throws: (any Error).self) { try await disk.save(changed) }
        await #expect(throws: (any Error).self) { try await disk.createProject(named: sign, icon: "home", repository: nil) }
        #expect(board.items() == before)
    }

    @Test("T09-52 A name with such a sign at an end is equal to the name without it", arguments: signs)
    func signAtAnEnd(_ sign: String) async throws {
        for name in ["Done\(sign)", "\(sign)Done", "\(sign) done \(sign)"] { expectRefusal(.duplicateName, name) }
        var project = BoardProject(id: "home", name: "Home")
        try project.addStatus("\(sign)Next\(sign)")
        #expect(project.statuses.map { scalars($0.name) } == ["To Do", "In Progress", "Next", "Done"].map(scalars))

        let created = try await disk.createProject(named: "\(sign)House\(sign)", icon: "home", repository: nil)
        #expect(scalars(created.name) == scalars("House"))
    }

    @Test("T09-52 An emoji keeps the signs that belong to it", arguments: emoji)
    func emojiKeepsItsSigns(_ name: String) async throws {
        board.write("home/project.md", text)
        board.write("home/a1.md", "---\ntitle: One\nstatus: To Do\n---\n")
        try await disk.renameStatus("To Do", to: name, in: "home")
        var project = try await loadProject()
        #expect(scalars(project.statuses[0].name) == scalars(name))
        #expect(scalars(try #require(try await disk.load().tasks.values.first).status) == scalars(name))

        project.name = name
        try await disk.save(project)
        #expect(scalars(try await loadProject().name) == scalars(name))
    }

    @Test("T09-52 A different sign after an emoji goes away, and the emoji stays", arguments: emoji)
    func signAfterAnEmoji(_ name: String) throws {
        for sign in ["\u{2800}", "\u{7}", "\u{200B}", " "] {
            var project = BoardProject(id: "home", name: "Home")
            try project.addStatus(name + sign)
            #expect(scalars(project.statuses[2].name) == scalars(name))
            #expect(throws: StatusError.duplicateName) { try project.addStatus(name) }
        }
    }

    @Test("T09-52 Names that an Agent wrote with such signs load, and stay when a different field changes",
          arguments: ["\u{FE0F}", "\u{E0020}", "\u{2800}"])
    func namesOfAnAgentStay(_ sign: String) async throws {
        let odd = "---\nname: Home\(sign)\nicon: home\nstatuses:\n  - \(sign) | blue\n  - Done | green | closed\n  - Done\(sign) | teal\n---\n"
        board.write("home/project.md", odd)
        var project = try await loadProject()
        #expect(scalars(project.name) == scalars("Home\(sign)"))
        #expect(project.statuses.map { scalars($0.name) } == [sign, "Done", "Done\(sign)"].map(scalars))
        project.icon = "server"
        try await disk.save(project)
        #expect(board.read("home/project.md") == odd.replacingOccurrences(of: "icon: home", with: "icon: server"))
    }
}
