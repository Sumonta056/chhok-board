import ChhokBoardKit
import Foundation
import Testing

private let example = """
---
name: Chhok Board
icon: board
repository: ~/Projects/chhok-board
statuses:
  - To Do | blue
  - In Progress | amber
  - Done | green | closed
---

"""

private let handmade = """
---
# written by the person
id: other
name:  "Old name"  # short
icon: 'server' # the box
repository: "~/Projects/old" # on this Mac
owner:   me
statuses: # columns
  - "To Do | blue"
  # an Agent works on these
  - In Progress | red
  - 'Done | green | closed'
notes: |
  first
    # second
---

Text\r
below
---
  the header\r

"""

private let small = "---\nname: Home\nowner: me # note\n---\n\nBody\n"

private let unknownColor = example.replacingOccurrences(of: "To Do | blue", with: "To Do | red")

private let defaultStatuses = ["To Do | blue", "In Progress | amber", "Done | green | closed"]

struct ProjectChange: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let apply: @Sendable (inout BoardProject) throws -> Void

    init(_ name: String, apply: @escaping @Sendable (inout BoardProject) throws -> Void) {
        testDescription = name
        self.apply = apply
    }
}

@Suite struct ProjectFileTests {
    private func bytes(_ text: String) -> [UInt8] {
        Array(text.utf8)
    }

    private func lines(_ text: String) -> [String] {
        text.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false).map { String(Substring($0)) }
    }

    private func windows(_ text: String) -> String {
        lines(text).joined(separator: "\r\n")
    }

    private func decode(_ text: String) throws(FormatError) -> BoardProject {
        try ProjectFile.decode(text, id: "home")
    }

    private func statuses(_ project: BoardProject) -> [String] {
        project.statuses.map { "\($0.name) | \($0.color.rawValue)\($0.closed ? " | closed" : "")" }
    }

    private func exampleText(with entries: [String]) -> String {
        example.replacingOccurrences(
            of: defaultStatuses.map { "  - \($0)\n" }.joined(), with: entries.map { "  - \($0)\n" }.joined()
        )
    }

    private func file(_ entries: [String]) -> String {
        "---\nname: Home\nstatuses:\n" + entries.map { "  - \($0)\n" }.joined() + "---\n"
    }

    private func isBadStatuses(_ error: any Error) -> Bool {
        guard case .badValue("statuses", _) = error as? FormatError else { return false }
        return true
    }

    private func expectNoChange(
        _ project: BoardProject, _ error: StatusError, sourceLocation: SourceLocation = #_sourceLocation,
        _ change: (inout BoardProject) throws -> Void
    ) {
        var changed = project
        #expect(throws: error, sourceLocation: sourceLocation) { try change(&changed) }
        #expect(changed == project, sourceLocation: sourceLocation)
    }

    @Test("All fields of the example are read, and the text stays the same")
    func readsAndWritesTheExample() throws {
        let project = try ProjectFile.decode(example, id: "chhok-board")
        #expect(project.id == "chhok-board")
        #expect(project.name == "Chhok Board")
        #expect(project.icon == "board")
        #expect(project.repository == "~/Projects/chhok-board")
        #expect(project.statuses.map(\.name) == ["To Do", "In Progress", "Done"])
        #expect(project.statuses.map(\.color) == [.blue, .amber, .green])
        #expect(project.statuses.map(\.closed) == [false, false, true])
        #expect(try ProjectFile.encode(project, over: example) == example)
    }

    @Test("T01-01 T01-03 T01-04 T01-05 A Project save without a change is the same byte for byte", arguments: [
        example,
        handmade,
        small,
        "\u{FEFF}" + example,
        example.replacingOccurrences(of: "\n", with: "\r\n"),
        "---\nname: Home\nicon:\nrepository:\nstatuses:\n---",
        "---\nname: Home\nstatuses: [Ideas | pink, \"Done | green | closed\"] # short\n---\nBody without an empty line",
        "---\nname: Home\nstatuses:\n- Ideas | pink\n- Done | green | closed\n---\n",
        "---\nname: \u{09DC} \u{09A1}\u{09BC}\n---\n\n\u{09DC} \u{09A1}\u{09BC}\n",
    ])
    func unchangedProjectIsTheSame(_ text: String) throws {
        #expect(try bytes(ProjectFile.encode(decode(text), over: text)) == bytes(text))
    }

    @Test("T01-02 T01-03 T01-24 One changed Project field changes only its own line", arguments: [
        ("name", ProjectChange("name") { $0.name = "New name" }),
        ("icon", ProjectChange("icon") { $0.icon = "pot" }),
        ("repository", ProjectChange("repository") { $0.repository = "~/Projects/new" }),
    ])
    func changesOneLineForOneField(_ key: String, _ change: ProjectChange) throws {
        var project = try decode(handmade)
        try change.apply(&project)
        let written = try ProjectFile.encode(project, over: handmade)
        #expect(try decode(written) == project)
        let before = lines(handmade)
        let after = lines(written)
        try #require(after.count == before.count)
        let changed = before.indices.filter { before[$0] != after[$0] }
        #expect(changed.map { before[$0].prefix { $0 != ":" } } == [key[...]])
    }

    @Test("T01-02 A changed name adds no missing key")
    func addsNoMissingKey() throws {
        var project = try decode(small)
        project.name = "House"
        #expect(try ProjectFile.encode(project, over: small) == small.replacingOccurrences(of: "Home", with: "House"))
    }

    @Test("T01-02 A Linked Repository can be added and removed")
    func changesTheRepository() throws {
        let without = example.replacingOccurrences(of: "repository: ~/Projects/chhok-board\n", with: "")
        var project = try decode(example)
        project.repository = nil
        #expect(try ProjectFile.encode(project, over: example) == without)

        project = try decode(small)
        project.repository = "~/My Projects/home"
        let written = try ProjectFile.encode(project, over: small)
        #expect(try decode(written) == project)
        #expect(lines(written).filter { !$0.hasPrefix("repository:") } == lines(small))
    }

    @Test("T01-02 A changed Status list changes only the lines of the Statuses", arguments: [
        (ProjectChange("add") { try $0.addStatus("In Review") },
         ["To Do | blue", "In Progress | amber", "In Review | purple", "Done | green | closed"]),
        (ProjectChange("rename") { try $0.renameStatus("In Progress", to: "Doing") },
         ["To Do | blue", "Doing | amber", "Done | green | closed"]),
        (ProjectChange("remove") { try $0.removeStatus("In Progress") }, ["To Do | blue", "Done | green | closed"]),
        (ProjectChange("move") { $0.moveStatus(from: 2, to: 0) },
         ["Done | green | closed", "To Do | blue", "In Progress | amber"]),
        (ProjectChange("close") { try $0.setClosed(true, for: "In Progress") },
         ["To Do | blue", "In Progress | amber | closed", "Done | green | closed"]),
        (ProjectChange("color") { $0.setColor(.pink, for: "Done") },
         ["To Do | blue", "In Progress | amber", "Done | pink | closed"]),
    ])
    func changesOnlyTheStatuses(_ change: ProjectChange, _ expected: [String]) throws {
        var project = try decode(example)
        try change.apply(&project)
        #expect(statuses(project) == expected)
        #expect(try ProjectFile.encode(project, over: example) == exampleText(with: expected))
        let written = try ProjectFile.encode(project, over: windows(example))
        #expect(bytes(written) == bytes(windows(exampleText(with: expected))))
    }

    @Test("T01-02 T01-03 A changed Status list leaves all text around it")
    func leavesTheTextAroundTheStatuses() throws {
        var project = try decode(handmade)
        try project.addStatus("In Review")
        let written = try ProjectFile.encode(project, over: handmade)
        #expect(try decode(written) == project)
        let before = lines(handmade)
        let after = lines(written)
        #expect(after.prefix { !$0.hasPrefix("statuses:") } == before.prefix { !$0.hasPrefix("statuses:") })
        #expect(after.drop { !$0.hasPrefix("notes:") } == before.drop { !$0.hasPrefix("notes:") })
        #expect(written.contains("# an Agent works on these"))
    }

    @Test("T01-04 A Project file with Windows line ends gives the same Project")
    func readsWindowsLineEnds() throws {
        #expect(try decode(windows(example)) == decode(example))
    }

    @Test("A new Project file has the form of the example")
    func writesANewFile() throws {
        #expect(try ProjectFile.encode(decode(example), over: nil) == example)
        #expect(try ProjectFile.encode(BoardProject(id: "home", name: "Chhok Board"), over: nil)
            == example.replacingOccurrences(of: "repository: ~/Projects/chhok-board\n", with: ""))
    }

    @Test("T01-02 A new Project file gives the same Project when it is read")
    func readsWhatItWrites() throws {
        var project = BoardProject(id: "home", name: "Home: \"#1\" ছক")
        project.icon = "server"
        project.repository = "~/My Projects/#1: home"
        for name in ["[x] Odd: name #1", "ছক", "- Later", "\"Quoted\""] { try project.addStatus(name) }
        #expect(try decode(ProjectFile.encode(project, over: nil)) == project)
    }

    @Test("A Project file that cannot be read is not written", arguments: [
        ("", FormatError.missingHeader),
        ("Only text\n", .missingHeader),
        ("---\nname: A\n", .unclosedHeader),
        ("---\nname: A\nname: B\n---\n", .badLine(3)),
        ("---\nname: A\nicon: [a, b]\n---\n", .badValue(key: "icon", value: "a, b")),
    ])
    func refusesABrokenFile(_ text: String, _ error: FormatError) {
        #expect(throws: error) { try decode(text) }
        #expect(throws: error) { try ProjectFile.encode(BoardProject(id: "home", name: "New"), over: text) }
    }

    @Test("T01-71 A list for a Project key with one value names the key and the entries", arguments: [
        "name", "icon", "repository",
    ], ["[a, b]", "\n  - a\n  - b"])
    func refusesAList(_ key: String, _ list: String) {
        let text = "---\n\(key == "name" ? "" : "name: A\n")\(key): \(list)\n---\n"
        #expect(throws: FormatError.badValue(key: key, value: "a, b")) { try decode(text) }
    }

    @Test("T01-72 T01-73 A YAML form that the app does not know is refused in a Project file", arguments: [
        ("name", ">\n  Long\n  text"), ("name", "{a: b}"), ("icon", "|\n  board"), ("repository", "&here ~/a"),
        ("statuses", "{a: b}"), ("statuses", "[To Do | blue"), ("statuses", "|\n  To Do | blue"),
        ("statuses", "\n  - name: To Do\n    color: blue"),
    ])
    func refusesUnknownForms(_ key: String, _ value: String) {
        let text = "---\n\(key == "name" ? "" : "name: A\n")\(key): \(value)\n---\n"
        let isBadValue = { (error: any Error) in
            guard case .badValue(key, _) = error as? FormatError else { return false }
            return true
        }
        #expect { try decode(text) } throws: { isBadValue($0) }
        #expect { try ProjectFile.encode(BoardProject(id: "home", name: "New"), over: text) } throws: { isBadValue($0) }
    }

    @Test("T01-60 A Project key without a value is the same as a missing key", arguments: [
        "icon:", "repository:", "statuses:", "icon: ''", "repository: \"  \"", "statuses: # later",
    ])
    func readsAnEmptyKey(_ line: String) throws {
        let source = small.replacingOccurrences(of: "owner: me # note", with: line)
        #expect(try decode(source) == BoardProject(id: "home", name: "Home"))
    }

    @Test("A new Project has the default icon and no Linked Repository")
    func hasDefaults() throws {
        let project = BoardProject(id: "home", name: "Home")
        #expect(project.id == "home")
        #expect(project.name == "Home")
        #expect(project.icon == "board")
        #expect(project.repository == nil)
        #expect(statuses(project) == defaultStatuses)
        #expect(try decode(small) == project)
    }

    @Test("T01-22 A Status name that is empty is refused", arguments: ["", " ", " \t "])
    func refusesAnEmptyName(_ name: String) {
        let project = BoardProject(id: "a", name: "A")
        expectNoChange(project, .emptyName) { try $0.addStatus(name) }
        expectNoChange(project, .emptyName) { try $0.renameStatus("To Do", to: name) }
    }

    @Test("T01-22 A Status name that exists is refused without case", arguments: ["Done", "done", "DONE"])
    func refusesAnEqualName(_ name: String) {
        let project = BoardProject(id: "a", name: "A")
        expectNoChange(project, .duplicateName) { try $0.addStatus(name) }
        expectNoChange(project, .duplicateName) { try $0.renameStatus("To Do", to: name) }
    }

    @Test("T01-22 A Status name with a pipe is refused", arguments: ["A | B", "A|B", "|"])
    func refusesAPipe(_ name: String) {
        let project = BoardProject(id: "a", name: "A")
        expectNoChange(project, .badCharacter) { try $0.addStatus(name) }
        expectNoChange(project, .badCharacter) { try $0.renameStatus("To Do", to: name) }
    }

    @Test("T01-23 The last open Status stays open")
    func keepsTheLastOpenStatus() throws {
        var project = BoardProject(id: "a", name: "A")
        try project.removeStatus("To Do")
        expectNoChange(project, .lastOpen) { try $0.removeStatus("In Progress") }
        expectNoChange(project, .lastOpen) { try $0.setClosed(true, for: "In Progress") }
    }

    @Test("T01-23 The last closed Status stays closed")
    func keepsTheLastClosedStatus() {
        let project = BoardProject(id: "a", name: "A")
        expectNoChange(project, .lastClosed) { try $0.removeStatus("Done") }
        expectNoChange(project, .lastClosed) { try $0.setClosed(false, for: "Done") }
    }

    @Test("T01-23 With two closed Statuses, one can be opened or removed")
    func changesOneOfTwoClosedStatuses() throws {
        var project = BoardProject(id: "a", name: "A")
        try project.setClosed(true, for: "In Progress")
        #expect(project.statuses.map(\.closed) == [false, true, true])
        var other = project
        try project.setClosed(false, for: "Done")
        #expect(project.statuses.map(\.closed) == [false, true, false])
        try other.removeStatus("Done")
        #expect(statuses(other) == ["To Do | blue", "In Progress | amber | closed"])
    }

    @Test("T01-23 A Status that already has the state is no error")
    func acceptsTheSameState() throws {
        var project = BoardProject(id: "a", name: "A")
        let before = project
        try project.setClosed(true, for: "Done")
        try project.setClosed(false, for: "To Do")
        #expect(project == before)
    }

    @Test("A new Status is open, goes before the first closed Status and gets the first unused color")
    func addsStatuses() throws {
        var project = BoardProject(id: "a", name: "A")
        for name in ["In Review", "Blocked", "Later"] { try project.addStatus(name) }
        #expect(statuses(project) == [
            "To Do | blue", "In Progress | amber", "In Review | purple", "Blocked | teal", "Later | pink", "Done | green | closed",
        ])
        try project.removeStatus("In Progress")
        try project.setClosed(true, for: "Blocked")
        try project.addStatus("Next")
        #expect(statuses(project) == [
            "To Do | blue", "In Review | purple", "Next | amber", "Blocked | teal | closed", "Later | pink", "Done | green | closed",
        ])
    }

    @Test("A renamed Status keeps its place, its color and its state")
    func renamesAStatus() throws {
        var project = BoardProject(id: "a", name: "A")
        try project.renameStatus("Done", to: "Shipped")
        #expect(statuses(project) == ["To Do | blue", "In Progress | amber", "Shipped | green | closed"])
        #expect(project.status(named: "Shipped")?.closed == true)
        #expect(project.status(named: "Done") == nil)
    }

    @Test("A Status that moves to a place before it leaves the order of the others")
    func movesAStatusBack() {
        var project = BoardProject(id: "a", name: "A")
        project.moveStatus(from: 1, to: 0)
        #expect(project.statuses.map(\.name) == ["In Progress", "To Do", "Done"])
        project.moveStatus(from: 2, to: 1)
        #expect(project.statuses.map(\.name) == ["In Progress", "Done", "To Do"])
        project.moveStatus(from: 1, to: 1)
        #expect(project.statuses.map(\.name) == ["In Progress", "Done", "To Do"])
    }

    @Test("T01-24 An unknown Status color is blue, and its text stays when a different field changes")
    func keepsAnUnknownColor() throws {
        var project = try decode(unknownColor)
        #expect(statuses(project) == defaultStatuses)
        #expect(try ProjectFile.encode(project, over: unknownColor) == unknownColor)
        project.name = "New"
        project.icon = "server"
        #expect(try ProjectFile.encode(project, over: unknownColor) == unknownColor
            .replacingOccurrences(of: "name: Chhok Board", with: "name: New")
            .replacingOccurrences(of: "icon: board", with: "icon: server"))
    }

    @Test("T01-24 An unknown Status color stays when a different Status changes", arguments: [
        (ProjectChange("add") { try $0.addStatus("In Review") },
         ["To Do | red", "In Progress | amber", "In Review | purple", "Done | green | closed"]),
        (ProjectChange("rename") { try $0.renameStatus("In Progress", to: "Doing") },
         ["To Do | red", "Doing | amber", "Done | green | closed"]),
        (ProjectChange("remove") { try $0.removeStatus("In Progress") }, ["To Do | red", "Done | green | closed"]),
        (ProjectChange("move") { $0.moveStatus(from: 1, to: 0) },
         ["In Progress | amber", "To Do | red", "Done | green | closed"]),
        (ProjectChange("color") { $0.setColor(.pink, for: "In Progress") },
         ["To Do | red", "In Progress | pink", "Done | green | closed"]),
    ])
    func keepsAnUnknownColorOfAnotherStatus(_ change: ProjectChange, _ expected: [String]) throws {
        var project = try decode(unknownColor)
        try change.apply(&project)
        #expect(try ProjectFile.encode(project, over: unknownColor) == exampleText(with: expected))
    }

    @Test("T01-24 A new color replaces an unknown color")
    func replacesAnUnknownColor() throws {
        var project = try decode(unknownColor)
        project.setColor(.teal, for: "To Do")
        #expect(try ProjectFile.encode(project, over: unknownColor)
            == example.replacingOccurrences(of: "To Do | blue", with: "To Do | teal"))
    }

    @Test("T01-25 A missing Status list gives the defaults, and a change writes all Statuses")
    func writesTheDefaultsAfterAChange() throws {
        var project = try decode(small)
        #expect(statuses(project) == defaultStatuses)
        try project.addStatus("In Review")
        let written = try ProjectFile.encode(project, over: small)
        #expect(written == small.replacingOccurrences(of: "# note\n", with: """
            # note
            statuses:
              - To Do | blue
              - In Progress | amber
              - In Review | purple
              - Done | green | closed

            """))
    }

    @Test("T01-26 A folder name is safe", arguments: [
        ("Home", "home"),
        ("Home Server!", "home-server"),
        ("  Home   Server  ", "home-server"),
        ("Home / Server: 2.0", "home-server-2-0"),
        ("ছক বোর্ড", "ছক-বোর্ড"),
        ("প্রকল্প ২", "প্রকল্প-২"),
        ("Café", "café"),
        ("../x", "x"),
        (".hidden", "hidden"),
        ("../..", "project"),
        ("", "project"),
        ("   ", "project"),
        ("!!!", "project"),
    ])
    func makesFolderNames(_ name: String, _ expected: String) {
        #expect(BoardProject.folderName(for: name, avoiding: []) == expected)
    }

    @Test("T01-26 A folder name that exists gets the next free number", arguments: [
        ("Home Server", ["home-server"], "home-server-2"),
        ("Home Server", ["home-server", "home-server-2"], "home-server-3"),
        ("Home Server", ["home-server-2"], "home-server"),
        ("Home Server", ["home"], "home-server"),
        ("ছক", ["ছক"], "ছক-2"),
        ("", ["project"], "project-2"),
    ])
    func makesUniqueFolderNames(_ name: String, _ used: [String], _ expected: String) {
        #expect(BoardProject.folderName(for: name, avoiding: Set(used)) == expected)
    }

    @Test("T01-75 A Status that moves forward has the new index after the move", arguments: [
        (0, 2, ["In Progress | amber", "Done | green | closed", "To Do | blue"]),
        (0, 1, ["In Progress | amber", "To Do | blue", "Done | green | closed"]),
        (1, 2, ["To Do | blue", "Done | green | closed", "In Progress | amber"]),
    ])
    func movesAStatusForward(_ from: Int, _ to: Int, _ expected: [String]) throws {
        var project = try decode(example)
        project.moveStatus(from: from, to: to)
        #expect(statuses(project) == expected)
        #expect(try ProjectFile.encode(project, over: example) == exampleText(with: expected))
    }

    @Test("T01-76 A move outside the list changes nothing", arguments: [
        (-1, 0), (3, 0), (0, -1), (0, 3), (3, 3), (-1, -1), (Int.min, Int.max),
    ])
    func ignoresAMoveOutsideTheList(_ from: Int, _ to: Int) {
        var project = BoardProject(id: "a", name: "A")
        let before = project
        project.moveStatus(from: from, to: to)
        #expect(project == before)
    }

    @Test("T01-77 A Project file without a name is refused and not written", arguments: [
        "icon: board", "name:", "name: \"\"", "name: '  '", "name: # note",
    ])
    func refusesAMissingName(_ line: String) {
        let text = "---\n\(line)\nowner: me\n---\n\nname: Body\n"
        #expect(throws: FormatError.missingKey("name")) { try decode(text) }
        #expect(throws: FormatError.missingKey("name")) {
            try ProjectFile.encode(BoardProject(id: "home", name: "New"), over: text)
        }
    }

    @Test("T01-78 An empty Status list gives the defaults and stays until the Statuses change")
    func readsAnEmptyStatusList() throws {
        let source = "---\nname: Home\nstatuses: []\nowner: me\n---\n"
        var project = try decode(source)
        #expect(project == BoardProject(id: "home", name: "Home"))
        #expect(try ProjectFile.encode(project, over: source) == source)
        project.name = "House"
        #expect(try ProjectFile.encode(project, over: source) == source.replacingOccurrences(of: "Home", with: "House"))
        project.name = "Home"
        project.setColor(.pink, for: "To Do")
        #expect(try ProjectFile.encode(project, over: source) == source.replacingOccurrences(
            of: "statuses: []", with: "statuses:\n  - To Do | pink\n  - In Progress | amber\n  - Done | green | closed"
        ))
    }

    @Test("T01-79 A list with only open Statuses loads, stays and can be repaired")
    func acceptsOnlyOpenStatuses() throws {
        let source = file(["Ideas | pink", "Plans | teal"])
        var project = try decode(source)
        #expect(statuses(project) == ["Ideas | pink", "Plans | teal"])
        #expect(try ProjectFile.encode(project, over: source) == source)
        try project.addStatus("Next")
        #expect(statuses(project) == ["Ideas | pink", "Plans | teal", "Next | blue"])
        try project.setClosed(true, for: "Plans")
        #expect(statuses(project) == ["Ideas | pink", "Plans | teal | closed", "Next | blue"])
        #expect(try ProjectFile.encode(project, over: source) == file(["Ideas | pink", "Plans | teal | closed", "Next | blue"]))
    }

    @Test("T01-79 A list with only closed Statuses loads, stays and can be repaired")
    func acceptsOnlyClosedStatuses() throws {
        let source = file(["Done | green | closed", "Dropped | pink | closed"])
        var project = try decode(source)
        #expect(statuses(project) == ["Done | green | closed", "Dropped | pink | closed"])
        #expect(try ProjectFile.encode(project, over: source) == source)
        var other = project
        try project.addStatus("Next")
        #expect(statuses(project) == ["Next | blue", "Done | green | closed", "Dropped | pink | closed"])
        try other.setClosed(false, for: "Dropped")
        #expect(statuses(other) == ["Done | green | closed", "Dropped | pink"])
    }

    @Test("T01-80 A Status name that is two times in a file is refused with the second name", arguments: [
        ("To Do | pink", "To Do"), ("to do | pink", "to do"), ("TO DO", "TO DO"), ("\"done | blue\"", "done"),
    ])
    func refusesAnEqualNameInAFile(_ entry: String, _ name: String) {
        let text = file(defaultStatuses + [entry])
        let error = FormatError.badValue(key: "statuses", value: name)
        #expect(throws: error) { try decode(text) }
        #expect(throws: error) { try ProjectFile.encode(BoardProject(id: "home", name: "New"), over: text) }
    }

    @Test("T01-81 T01-83 A Status entry that is not correct is refused and not written over", arguments: [
        "", "\"\"", "\"  \"", "| blue", "\" | blue | closed\"", "|", "| |",
        "Done | green | closed | x", "Done | green | closed |", "Done | green | shut", "Done | green | open", "Done | closed | green",
    ])
    func refusesAWrongEntry(_ entry: String) {
        let text = file(["To Do | blue", entry, "Shipped | green | closed"])
        #expect { try decode(text) } throws: { isBadStatuses($0) }
        #expect { try ProjectFile.encode(BoardProject(id: "home", name: "New"), over: text) } throws: { isBadStatuses($0) }
    }

    @Test("T01-82 T01-84 A short entry and other forms are read, and their text stays until that Status changes", arguments: [
        ("Later", "Later | blue"),
        ("Later | closed", "Later | blue | closed"),
        ("Later | Teal", "Later | teal"),
        ("Later | TEAL | CLOSED", "Later | teal | closed"),
        ("Later|teal|closed", "Later | teal | closed"),
        ("Later  |  teal", "Later | teal"),
    ])
    func readsOtherForms(_ entry: String, _ expected: String) throws {
        let source = file(["To Do | blue", entry, "Done | green | closed"])
        var project = try decode(source)
        #expect(statuses(project) == ["To Do | blue", expected, "Done | green | closed"])
        #expect(try ProjectFile.encode(project, over: source) == source)
        project.setColor(.purple, for: "Done")
        #expect(try ProjectFile.encode(project, over: source) == file(["To Do | blue", entry, "Done | purple | closed"]))
        project.setColor(.pink, for: "Later")
        let changed = expected.contains("closed") ? "Later | pink | closed" : "Later | pink"
        #expect(try ProjectFile.encode(project, over: source) == file(["To Do | blue", changed, "Done | purple | closed"]))
    }

    @Test("T01-85 Statuses as plain text on one line are one Status", arguments: [
        ("To Do | teal", "To Do | teal"), ("To Do, Done", "To Do, Done | blue"), ("Done | green | closed", "Done | green | closed"),
    ])
    func readsStatusesAsText(_ text: String, _ expected: String) throws {
        let source = "---\nname: Home\nstatuses: \(text)\n---\n"
        let project = try decode(source)
        #expect(statuses(project) == [expected])
        #expect(try ProjectFile.encode(project, over: source) == source)
    }

    @Test("T01-86 A Status can get the same name or a different case", arguments: ["To Do", "to do", "TO DO"])
    func changesTheCaseOfAName(_ name: String) throws {
        var project = try decode(example)
        try project.renameStatus("To Do", to: name)
        let expected = ["\(name) | blue", "In Progress | amber", "Done | green | closed"]
        #expect(statuses(project) == expected)
        #expect(try ProjectFile.encode(project, over: example) == exampleText(with: expected))
    }

    @Test("T01-87 Spaces around a Status name go away before the checks")
    func trimsNames() throws {
        var project = BoardProject(id: "a", name: "A")
        try project.addStatus("  In Review ")
        try project.renameStatus("To Do", to: " Next  ")
        #expect(project.statuses.map(\.name) == ["Next", "In Progress", "In Review", "Done"])
        try project.renameStatus("Next", to: " next ")
        #expect(project.statuses[0].name == "next")
        expectNoChange(project, .duplicateName) { try $0.addStatus(" done ") }
        expectNoChange(project, .duplicateName) { try $0.renameStatus("next", to: " done ") }
    }

    @Test("T01-88 A Status name with a line end is refused", arguments: ["A\nB", "A\r\nB", "A\rB"])
    func refusesALineEnd(_ name: String) {
        let project = BoardProject(id: "a", name: "A")
        expectNoChange(project, .badCharacter) { try $0.addStatus(name) }
        expectNoChange(project, .badCharacter) { try $0.renameStatus("To Do", to: name) }
    }

    @Test("T01-89 A Status that does not exist changes nothing", arguments: [
        ProjectChange("rename") { try $0.renameStatus("Gone", to: "Next") },
        ProjectChange("rename again") { try $0.renameStatus("Gone", to: "Done") },
        ProjectChange("remove") { try $0.removeStatus("Gone") },
        ProjectChange("close") { try $0.setClosed(true, for: "Gone") },
        ProjectChange("open") { try $0.setClosed(false, for: "Gone") },
        ProjectChange("color") { $0.setColor(.pink, for: "Gone") },
    ])
    func ignoresAnUnknownStatus(_ change: ProjectChange) throws {
        var project = BoardProject(id: "a", name: "A")
        let before = project
        try change.apply(&project)
        #expect(project == before)
    }

    @Test("T01-90 The colors repeat in their order when all are used")
    func repeatsColors() throws {
        var project = BoardProject(id: "a", name: "A")
        for number in 4...13 { try project.addStatus("S\(number)") }
        let added = (4...13).map { project.status(named: "S\($0)")?.color }
        #expect(added == [.purple, .teal, .pink, .blue, .amber, .green, .purple, .teal, .pink, .blue])
    }

    @Test("T01-90 A free color comes before a repeated color")
    func usesAFreeColorFirst() throws {
        var project = BoardProject(id: "a", name: "A")
        for number in 4...8 { try project.addStatus("S\(number)") }
        try project.removeStatus("S5")
        try project.addStatus("New")
        #expect(project.status(named: "New")?.color == .teal)
    }

    @Test("T01-91 A used folder name counts without case", arguments: [
        (["Home-Server"], "home-server-2"), (["HOME-SERVER", "Home-Server-2"], "home-server-3"),
    ])
    func comparesFolderNamesWithoutCase(_ used: [String], _ expected: String) {
        #expect(BoardProject.folderName(for: "Home Server", avoiding: Set(used)) == expected)
    }

    @Test("T01-92 A used folder name counts in both Unicode forms", arguments: [
        ("Caf\u{E9}", "cafe\u{301}"), ("Cafe\u{301}", "caf\u{E9}"), ("Caf\u{E9}", "CAFE\u{301}"),
    ])
    func comparesFolderNamesInBothForms(_ name: String, _ used: String) {
        #expect(BoardProject.folderName(for: name, avoiding: [used]) == "caf\u{E9}-2")
    }

    @Test("T01-93 A long name is cut to 80 characters before the number")
    func cutsALongName() {
        let cut = String(repeating: "ছ", count: 80)
        #expect(BoardProject.folderName(for: String(repeating: "ছ", count: 300), avoiding: []) == cut)
        #expect(BoardProject.folderName(for: cut, avoiding: []) == cut)
        #expect(BoardProject.folderName(for: String(repeating: "ছ", count: 301), avoiding: [cut]) == cut + "-2")
        let word = String(repeating: "a", count: 79)
        #expect(BoardProject.folderName(for: word + " and more", avoiding: []) == word)
    }

    @Test("T01-93 The disk accepts the folder of a long name", arguments: [
        "a", "ছ", "কি", "ক্ষ্ম", "স্ত্রী", "\u{E9}", "\u{1D49C}", "e" + String(repeating: "\u{301}", count: 20),
    ])
    func makesAFolderForALongName(_ letter: String) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "ChhokBoardTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        var used: Set<String> = []
        for _ in 1...11 {
            let name = BoardProject.folderName(for: String(repeating: letter, count: 300), avoiding: used)
            #expect(name.count <= 83)
            #expect(!used.contains(name))
            try FileManager.default.createDirectory(at: root.appending(path: name), withIntermediateDirectories: false)
            used.insert(name)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).count == 11)
    }

    @Test("T01-94 A sign without width goes away and does not split the word", arguments: [
        ("র\u{200D}্যাব", "র্যাব"), ("র\u{200C}্যাব", "র্যাব"), ("র\u{200D}্যাব ২", "র্যাব-২"), ("\u{200D}\u{200C}", "project"),
    ])
    func removesSignsWithoutWidth(_ name: String, _ expected: String) {
        #expect(BoardProject.folderName(for: name, avoiding: []) == expected)
    }

    @Test("T01-95 A changed Status list keeps its comment lines below it")
    func movesCommentsBelowTheStatuses() throws {
        let source = """
        ---
        name: Home
        statuses:
          - "To Do | blue"
          # an Agent works on these
          - In Progress | red # ask first
          # the last one
          - 'Done | green | closed'
        owner: me # note
        ---

        """
        var project = try decode(source)
        #expect(try ProjectFile.encode(project, over: source) == source)
        try project.addStatus("In Review")
        #expect(try ProjectFile.encode(project, over: source) == """
        ---
        name: Home
        statuses:
          - To Do | blue
          - In Progress | red
          - In Review | amber
          - Done | green | closed
          # an Agent works on these
          # the last one
        owner: me # note
        ---

        """)
    }

    @Test("T01-96 A Status is found only by its exact name")
    func findsTheExactName() {
        let project = BoardProject(id: "a", name: "A")
        #expect(project.status(named: "In Progress")?.color == .amber)
        for name in ["in progress", "IN PROGRESS", " In Progress", "Gone", ""] { #expect(project.status(named: name) == nil) }
    }

    @Test("T01-125 A Project with escapes from an Agent loads, and a save keeps its lines")
    func readsEscapesFromAnAgent() throws {
        let source = #"""
        ---
        name: "\u099b\u0995 \u2014 A"
        statuses:
          - "\u0995 | blue"
          - "Done \ud83d\ude00 | green | closed"
        ---

        """#
        var project = try decode(source)
        #expect(project.name == "ছক — A")
        #expect(statuses(project) == ["ক | blue", "Done 😀 | green | closed"])
        #expect(try ProjectFile.encode(project, over: source) == source)
        project.icon = "server"
        #expect(lines(try ProjectFile.encode(project, over: source)).filter { $0 != "icon: server" } == lines(source))
        project.setColor(.pink, for: "ক")
        #expect(statuses(try decode(ProjectFile.encode(project, over: source))) == ["ক | pink", "Done 😀 | green | closed"])
    }

    @Test("T01-126 A Status in quotes that cannot be read is refused and not written over", arguments: [
        #""Later \q | red""#, #""\ud83d | red""#, #""Later | red"#, "'Later | red", #""Later" | red"#, "'Later' | red",
    ])
    func refusesBrokenQuotesInAStatus(_ entry: String) {
        let text = file(["To Do | blue", entry, "Done | green | closed"])
        #expect { try decode(text) } throws: { isBadStatuses($0) }
        #expect { try ProjectFile.encode(BoardProject(id: "home", name: "New"), over: text) } throws: { isBadStatuses($0) }
    }

    @Test("T01-129 A Status that starts with a bracket has its color and its state before a note")
    func readsABracketInAStatus() throws {
        let source = file(["[WIP] Doing | amber # note", "[WIP] Done | green | closed # note"])
        var project = try decode(source)
        #expect(statuses(project) == ["[WIP] Doing | amber", "[WIP] Done | green | closed"])
        #expect(try ProjectFile.encode(project, over: source) == source)
        project.setColor(.pink, for: "[WIP] Doing")
        #expect(statuses(try decode(ProjectFile.encode(project, over: source))) == ["[WIP] Doing | pink", "[WIP] Done | green | closed"])
    }

    @Test("T01-130 A Status with a key and a value in quotes is refused and not written over", arguments: [
        "name: \"Later\"", "name: 'Later | red'",
    ])
    func refusesAKeyWithQuotesInAStatus(_ entry: String) {
        let text = file(["To Do | blue", entry, "Done | green | closed"])
        #expect { try decode(text) } throws: { isBadStatuses($0) }
        #expect { try ProjectFile.encode(BoardProject(id: "home", name: "New"), over: text) } throws: { isBadStatuses($0) }
    }
}
