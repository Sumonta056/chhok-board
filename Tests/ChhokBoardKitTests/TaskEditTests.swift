import ChhokBoardKit
import Foundation
import Testing

private let original = "---\ntitle: Task t1\nstatus: To Do\norder: 1000\n---\n"

@MainActor
@Suite struct TaskEditTests {
    private let board = TemporaryBoard()
    private let path = "home/t1.md"
    private let key = TaskKey(project: "home", id: "t1")

    private func cards(_ model: BoardModel, in project: String = "home") -> [[String]] {
        model.columns(of: project).map { $0.tasks.map(\.id) }
    }

    private func write(_ id: String, status: String, order: String?, in project: String = "home") {
        let line = order.map { "order: \($0)\n" } ?? ""
        board.write("\(project)/\(id).md", "---\ntitle: Task \(id)\nstatus: \(status)\n\(line)---\n")
    }

    private func expectSaved(_ model: BoardModel) async throws {
        await model.flush()
        #expect(model.saveError == nil)
        #expect(model.conflicts.isEmpty)
        #expect(!model.hasUnsavedEdits)
        let snapshot = try await BoardDisk(root: board.root).load()
        #expect(snapshot.problems.isEmpty)
        #expect(snapshot.tasks == model.tasks)
    }

    @Test("T04-18 An empty title is refused, the last title stays, and the file does not change", arguments: [
        "", "   ", "\n", " \t\r\n ", "\u{85}\u{2028} \u{2029}",
    ])
    func emptyTitle(_ text: String) async throws {
        let model = try await makeModel(board)
        let before = board.items()
        model.setTitle(text, for: key)
        #expect(model.tasks[key]?.title == "Task t1")
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        #expect(model.saveError == nil)
        #expect(board.items() == before)
    }

    @Test("T04-18 An empty title after an unsaved title keeps the unsaved title")
    func emptyTitleAfterAnEdit() async throws {
        let model = try await makeModel(board)
        model.setTitle("New title", for: key)
        model.setTitle("", for: key)
        #expect(model.tasks[key]?.title == "New title")
        try await expectSaved(model)
        #expect(board.read(path) == original.replacingOccurrences(of: "Task t1", with: "New title"))
    }

    @Test("T04-18 A line break in the title becomes one space", arguments: [
        "One\nline", "One\r\nline", "One\rline", "One\u{2028}line", "One \n\n line", "\nOne line\n",
    ])
    func lineBreakInTheTitle(_ text: String) async throws {
        let model = try await makeModel(board)
        model.setTitle(text, for: key)
        #expect(model.tasks[key]?.title == "One line")
        try await expectSaved(model)
        #expect(board.read(path) == original.replacingOccurrences(of: "Task t1", with: "One line"))
    }

    @Test("T04-18 Spaces at the ends of the title are not in the file", arguments: ["New ", "  New", " New \t"])
    func spacesAroundTheTitle(_ text: String) async throws {
        let model = try await makeModel(board)
        model.setTitle(text, for: key)
        try await expectSaved(model)
        #expect(model.tasks[key]?.title == "New")
        #expect(board.read(path) == original.replacingOccurrences(of: "Task t1", with: "New"))
    }

    @Test("T04-19 Tags have no spaces at the ends, no empty names and no equal names without case", arguments: [
        (" Bug, design ,bug,, ", ["Bug", "design"]),
        ("BUG,Bug,bug", ["BUG"]),
        ("design,Bug,Design,bug,files", ["design", "Bug", "files"]),
        ("Änderung, änderung", ["Änderung"]),
        (" home server ,Bug", ["home server", "Bug"]),
        ("#1, a: b, [x], \"q\"", ["#1", "a: b", "[x]", "\"q\""]),
    ] as [(String, [String])])
    func tagsAreClean(_ text: String, _ expected: [String]) async throws {
        let model = try await makeModel(board)
        model.setTags(text, for: key)
        #expect(model.tasks[key]?.tags == expected)
        try await expectSaved(model)
        #expect(model.tasks[key]?.tags == expected)
    }

    @Test("T04-19 Tags without a name remove all Tags and their line in the file", arguments: ["", "  ", " , ,,"])
    func tagsAreRemoved(_ text: String) async throws {
        let model = try await makeModel(board)
        model.setTags("Bug, Design", for: key)
        try await expectSaved(model)
        try #require(board.read(path).contains("tags:"))

        model.setTags(text, for: key)
        #expect(model.tasks[key]?.tags == [])
        try await expectSaved(model)
        #expect(board.read(path) == original)
    }

    @Test("T04-55 A line break in the Tags becomes a space, and the file can be read", arguments: [
        ("Bug\ndesign", ["Bug design"]),
        ("Bug\r\ndesign, files", ["Bug design", "files"]),
        ("Bug,\ndesign\n", ["Bug", "design"]),
        ("Bug\u{2028}design", ["Bug design"]),
        ("\n,\r\n", []),
    ] as [(String, [String])])
    func lineBreakInTheTags(_ text: String, _ expected: [String]) async throws {
        let model = try await makeModel(board)
        model.setTags(text, for: key)
        #expect(model.tasks[key]?.tags == expected)
        try await expectSaved(model)
        #expect(model.tasks[key]?.tags == expected)
    }

    @Test("T04-20 A new Due Date has the Reminder time 09:00, and both go away with the date")
    func dueDateIsSetChangedAndRemoved() async throws {
        let first = try #require(Day("2026-12-25"))
        let second = try #require(Day("2027-01-02"))
        let afternoon = try #require(ClockTime("14:30"))
        let model = try await makeModel(board)

        model.setDue(first, for: key)
        #expect(model.tasks[key]?.due == Due(day: first, remind: .morning))
        try await expectSaved(model)
        #expect(board.read(path).contains("due: 2026-12-25\n"))

        model.setRemind(afternoon, for: key)
        #expect(model.tasks[key]?.due == Due(day: first, remind: afternoon))
        try await expectSaved(model)
        #expect(board.read(path).contains("remind: 14:30\n"))

        model.setDue(second, for: key)
        #expect(model.tasks[key]?.due == Due(day: second, remind: afternoon))
        try await expectSaved(model)

        model.setDue(nil, for: key)
        #expect(model.tasks[key]?.due == nil)
        try await expectSaved(model)
        #expect(board.read(path) == original)

        model.setDue(first, for: key)
        #expect(model.tasks[key]?.due == Due(day: first, remind: .morning))
        try await expectSaved(model)
    }

    @Test("T04-20 A Reminder time without a Due Date changes nothing")
    func reminderWithoutADueDate() async throws {
        let model = try await makeModel(board)
        let before = board.items()
        model.setRemind(try #require(ClockTime("14:30")), for: key)
        #expect(model.tasks[key]?.due == nil)
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        #expect(board.items() == before)
    }

    @Test("T04-20 A new Due Date starts at 09:00 when the file has a Reminder time without a Due Date")
    func unusedReminderInTheFile() async throws {
        let day = try #require(Day("2026-12-25"))
        let model = try await makeModel(board)
        board.write(path, original.replacingOccurrences(of: "order:", with: "remind: 15:00\norder:"))
        await model.reload()
        model.setDue(day, for: key)
        try await expectSaved(model)
        #expect(model.tasks[key]?.due == Due(day: day, remind: .morning))
    }

    @Test("T04-21 A Task goes to the end of the new column, for all positions in that column", arguments: [
        [], ["1000"], ["5000", "3000"], ["-1000"], ["500", "500"], [nil], ["1000", nil], [nil, nil],
        ["1e17"], ["1e300"], ["1.7e308"],
    ] as [[String?]])
    func endOfTheNewColumn(_ orders: [String?]) async throws {
        let model = try await makeModel(board)
        for (index, order) in orders.enumerated() { write("z\(index)", status: "Done", order: order) }
        await model.reload()
        let old = cards(model)[2]
        try #require(old.count == orders.count)

        model.setStatus("Done", for: key)
        #expect(model.tasks[key]?.status == "Done")
        #expect(cards(model) == [["t2", "t3"], [], old + ["t1"]])
        try await expectSaved(model)
        #expect(cards(model) == [["t2", "t3"], [], old + ["t1"]])
    }

    @Test("T04-21 A Task that goes to another column and back is last, and the other files do not change")
    func anotherColumnAndBack() async throws {
        let model = try await makeModel(board)
        let before = board.items().filter { $0.value.type == .typeRegular && $0.key != path }
        model.setStatus("In Progress", for: key)
        #expect(cards(model) == [["t2", "t3"], ["t1"], []])
        try await expectSaved(model)
        model.setStatus("To Do", for: key)
        #expect(cards(model) == [["t2", "t3", "t1"], [], []])
        try await expectSaved(model)
        #expect(board.items().filter { $0.value.type == .typeRegular && $0.key != path } == before)
    }

    @Test("T04-21 The same Status keeps the position and does not change the file")
    func sameStatus() async throws {
        let model = try await makeModel(board)
        let before = board.items()
        model.setStatus("To Do", for: key)
        #expect(cards(model) == [["t1", "t2", "t3"], [], []])
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        #expect(board.items() == before)
    }

    @Test("T04-21 A Task goes after a card that the filter hides")
    func hiddenCardInTheNewColumn() async throws {
        let model = try await makeModel(board)
        write("z1", status: "Done", order: "9000")
        await model.reload()
        model.filter.search = "t1"
        try #require(cards(model) == [["t1"], [], []])
        model.setStatus("Done", for: key)
        model.filter = BoardFilter()
        #expect(cards(model) == [["t2", "t3"], [], ["z1", "t1"]])
    }

    @Test("T04-21 A Task goes after a Task with an unknown Status in the first column, and that file does not change")
    func unknownStatusInTheNewColumn() async throws {
        let model = try await makeModel(board)
        write("u1", status: "Waiting", order: "9000")
        write("z1", status: "Done", order: "1000")
        await model.reload()
        let unknown = board.read("home/u1.md")
        model.setStatus("To Do", for: TaskKey(project: "home", id: "z1"))
        #expect(cards(model) == [["t1", "t2", "t3", "u1", "z1"], [], []])
        try await expectSaved(model)
        #expect(board.read("home/u1.md") == unknown)
    }

    @Test("T04-53 The first Status for a Task with an unknown Status is in the file, and the Task goes to the end")
    func firstStatusForAnUnknownStatus() async throws {
        let model = try await makeModel(board)
        board.write(path, original.replacingOccurrences(of: "To Do", with: "Waiting"))
        await model.reload()
        try #require(model.hasUnknownStatus(key))
        try #require(cards(model) == [["t1", "t2", "t3"], [], []])

        model.setStatus("To Do", for: key)
        #expect(!model.hasUnknownStatus(key))
        #expect(cards(model) == [["t2", "t3", "t1"], [], []])
        try await expectSaved(model)
        #expect(cards(model) == [["t2", "t3", "t1"], [], []])
        #expect(board.read(path).contains("status: To Do\n"))
    }

    @Test("T04-54 A Status that the Project does not have changes nothing", arguments: ["Blocked", "done", "", " Done"])
    func statusThatTheProjectDoesNotHave(_ name: String) async throws {
        let model = try await makeModel(board)
        let tasks = model.tasks
        let before = board.items()
        model.setStatus(name, for: key)
        #expect(model.tasks == tasks)
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        #expect(model.saveError == nil)
        #expect(board.items() == before)
    }

    @Test("T04-21 Only the Task of the correct Project moves when another Project has the same IDs")
    func sameIDInAnotherProject() async throws {
        let model = try await makeModel(board)
        board.write("work/project.md", "---\nname: Work\n---\n")
        write("t1", status: "To Do", order: "1000", in: "work")
        write("t2", status: "Done", order: "9000", in: "work")
        await model.reload()
        model.setStatus("Done", for: key)
        #expect(cards(model) == [["t2", "t3"], [], ["t1"]])
        #expect(cards(model, in: "work") == [["t1"], [], ["t2"]])
        try await expectSaved(model)
    }

    @Test("T04-45 The fields of a Task that does not exist change nothing and make no file")
    func fieldsOfAMissingTask() async throws {
        let model = try await makeModel(board)
        let tasks = model.tasks
        let before = board.items()
        for key in [TaskKey(project: "home", id: "gone"), TaskKey(project: "gone", id: "t1")] {
            model.setTitle("New", for: key)
            model.setTags("Bug", for: key)
            model.setDue(try #require(Day("2026-12-25")), for: key)
            model.setRemind(.morning, for: key)
            model.setStatus("Done", for: key)
        }
        #expect(model.tasks == tasks)
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        #expect(model.saveError == nil)
        #expect(board.items() == before)
    }

    @Test("Edits of the fields show no notice")
    func noNoticeAfterAnEdit() async throws {
        let model = try await makeModel(board)
        model.setTitle("New", for: key)
        model.setStatus("Done", for: key)
        await model.flush()
        let notice: Notice? = model.notice
        #expect(notice == nil)
    }
}
