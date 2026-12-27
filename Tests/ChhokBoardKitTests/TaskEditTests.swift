@testable import ChhokBoardKit
import Foundation
import Testing

private let original = "---\ntitle: Task t1\nstatus: To Do\norder: 1000\n---\n"

@MainActor
@Suite(.mainActorLimit) struct TaskEditTests {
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

    @Test("T04-59 A title that the person deletes letter by letter comes back in the model and in the file",
          arguments: [[], [1], [3, 6], [1, 2, 3, 4, 5, 6]], ["", "  ", "\n"])
    func deletedTitleComesBack(_ saves: [Int], _ blank: String) async throws {
        let model = try await makeModel(board)
        let first = "Task t1"
        for count in 1..<first.count {
            let text = String(first.dropLast(count))
            model.setTitle(text, for: key, first: first)
            #expect(model.tasks[key]?.title == text.singleLine)
            guard saves.contains(count) else { continue }
            await model.flush()
            #expect(board.read(path) == original.replacingOccurrences(of: first, with: text.singleLine))
        }
        model.setTitle(blank, for: key, first: first)
        #expect(model.tasks[key]?.title == first)
        try await expectSaved(model)
        #expect(model.tasks[key]?.title == first)
        #expect(board.read(path) == original)
    }

    @Test("T04-59 The person can type a new title after the field was empty")
    func newTitleAfterAnEmptyField() async throws {
        let model = try await makeModel(board)
        for text in ["T", "", "N", "New"] { model.setTitle(text, for: key, first: "Task t1") }
        #expect(model.tasks[key]?.title == "New")
        try await expectSaved(model)
        #expect(board.read(path) == original.replacingOccurrences(of: "Task t1", with: "New"))
    }

    @Test("T04-59 An empty field without an earlier letter does not change the file")
    func emptyFieldWithoutAnEarlierLetter() async throws {
        let model = try await makeModel(board)
        let before = board.items()
        model.setTitle("", for: key, first: "Task t1")
        #expect(model.tasks[key]?.title == "Task t1")
        try await expectSaved(model)
        #expect(board.items() == before)
    }

    private func expectMoveBesideUnknownTasks(
        known: [String?], unknown: [String?], from status: String
    ) async throws {
        let model = try await makeModel(board)
        for id in ["t2", "t3"] { write(id, status: "In Progress", order: "1000") }
        for (index, order) in known.enumerated() { write("k\(index)", status: "To Do", order: order) }
        for (index, order) in unknown.enumerated() { write("u\(index)", status: "Waiting", order: order) }
        write("t1", status: status, order: "500")
        await model.reload()
        let files = board.items().filter { $0.key.hasPrefix("home/u") }
        try #require(files.count == unknown.count)
        let knownBefore = cards(model)[0].filter { $0.hasPrefix("k") }
        try #require(knownBefore.count == known.count)

        model.setStatus("To Do", for: key)
        let column = cards(model)[0]
        let place = try #require(column.firstIndex(of: "t1"))
        let after = column[(place + 1)...]
        #expect(column.count == known.count + unknown.count + 1)
        #expect(column.filter { $0.hasPrefix("k") } == knownBefore)
        #expect(after.allSatisfy { id in
            unknown.indices.contains { "u\($0)" == id && unknown[$0] == nil }
        }, "\(column)")

        try await expectSaved(model)
        #expect(cards(model)[0] == column)
        #expect(board.items().filter { $0.key.hasPrefix("home/u") } == files)
    }

    @Test("T04-60 A move beside Tasks with an unknown Status does not change their files, and the Task goes last",
          arguments: [[], ["1000", "2000"], [nil, nil], ["1000", nil], ["500", "500"]] as [[String?]], [
              ["9000"], ["1500"], ["-1000"], [nil], [nil, nil], ["9000", nil], ["1500", "1500"], ["1e17"], ["1e300"],
          ] as [[String?]])
    func moveBesideUnknownTasks(_ known: [String?], _ unknown: [String?]) async throws {
        try await expectMoveBesideUnknownTasks(known: known, unknown: unknown, from: "Done")
    }

    @Test("T04-60 A Task with an unknown Status that moves does not change the files of other unknown Tasks",
          arguments: [["1000", "2000"], [nil, nil]] as [[String?]], [["9000"], [nil], ["9000", nil]] as [[String?]])
    func unknownTaskMovesBesideUnknownTasks(_ known: [String?], _ unknown: [String?]) async throws {
        try await expectMoveBesideUnknownTasks(known: known, unknown: unknown, from: "Blocked")
    }

    @Test("T04-61 An edit of a Description keeps each character that is not a normal line end", arguments: [
        "\u{2028}", "\u{2029}", "\u{85}", "\u{0B}", "\u{0C}",
    ])
    func otherLineBreaksStay(_ character: String) async throws {
        let model = try await makeModel(board)
        let text = "One\(character)two\n\(character)\nThree\(character)\n"
        board.write(path, original + "\n" + text)
        await model.reload()
        try #require(model.tasks[key]?.description == text)

        model.setDescription(text + "Four\n", for: key)
        #expect(model.tasks[key]?.description == text + "Four\n")
        try await expectSaved(model)
        #expect(board.read(path) == original + "\n" + text + "Four\n")
    }

    @Test("T04-61 Windows and old Mac line ends in a Description become normal line ends", arguments: [
        ("One\r\nTwo\r\n", "One\nTwo\n"),
        ("One\rTwo\r", "One\nTwo\n"),
        ("One\r\n\r\nTwo\n", "One\n\nTwo\n"),
        ("One\r\r\nTwo\n", "One\n\nTwo\n"),
        ("One\n\rTwo\n", "One\n\nTwo\n"),
        ("One\u{2028}a\r\nTwo\u{0C}\r", "One\u{2028}a\nTwo\u{0C}\n"),
    ])
    func lineEndsOfADescription(_ text: String, _ expected: String) async throws {
        let model = try await makeModel(board)
        model.setDescription(text, for: key)
        #expect(model.tasks[key]?.description == expected)
        try await expectSaved(model)
        #expect(board.read(path) == original + "\n" + expected)
    }

    @Test("T04-61 The same Description, or a Task that does not exist, changes nothing")
    func descriptionWithoutAChange() async throws {
        let model = try await makeModel(board)
        board.write(path, original + "\nOne\nTwo\n")
        await model.reload()
        let tasks = model.tasks
        let before = board.items()
        model.setDescription("One\r\nTwo\r\n", for: key)
        model.setDescription("New", for: TaskKey(project: "home", id: "gone"))
        #expect(model.tasks == tasks)
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        #expect(board.items() == before)
    }

    @Test("T04-62 A move to a column does not make the removed file of a different Task again", arguments: [false, true])
    func moveBesideARemovedFile(_ isRemovedFirst: Bool) async throws {
        let model = try await makeModel(board)
        write("d1", status: "Done", order: nil)
        await model.reload()
        let file = board.root.appending(path: "home/d1.md")
        if isRemovedFirst { try FileManager.default.removeItem(at: file) }
        model.setStatus("Done", for: key)
        #expect(cards(model)[2] == ["d1", "t1"])
        if !isRemovedFirst { try FileManager.default.removeItem(at: file) }
        await model.flush()

        #expect(board.names(in: "home") == ["project.md", "t1.md", "t2.md", "t3.md"])
        #expect(board.read(path).contains("status: Done\n"))
        #expect(model.saveError == nil)
        #expect(model.conflicts.isEmpty)
        #expect(!model.hasUnsavedEdits)
        await model.reload()
        #expect(cards(model) == [["t2", "t3"], [], ["t1"]])
    }

    private func makeTaggedModel(_ tags: [String: String]) async throws -> BoardModel {
        let model = try await makeModel(board)
        for (id, tags) in tags {
            board.write("home/\(id).md", "---\ntitle: Task \(id)\nstatus: To Do\ntags: [\(tags)]\norder: 1000\n---\n")
        }
        await model.reload()
        model.filter.tag = "Bug"
        return model
    }

    @Test("T04-65 The Tag filter stays during an edit, and after the save it is a Tag that a Task has, or all Tags",
          arguments: [
              ("", nil, nil), ("Bugs", nil, nil), ("Design", nil, nil), ("bug", nil, "bug"), ("Design, BUG", nil, "BUG"),
              ("", "Bug", "Bug"), ("", "bug", "bug"), ("bug", "Bug", "Bug"),
          ] as [(String, String?, String?)])
    func tagFilterAfterAnEdit(_ text: String, _ other: String?, _ expected: String?) async throws {
        let model = try await makeTaggedModel(["t1": "Bug", "t2": other ?? "Files"])
        model.setTags(text, for: key)
        #expect(model.filter.tag == "Bug")
        try await expectSaved(model)
        #expect(model.filter.tag == expected)
        #expect(!cards(model)[0].isEmpty)
    }

    @Test("T04-65 Only the Tag of the filter goes away after the save")
    func otherFiltersStay() async throws {
        let model = try await makeTaggedModel(["t1": "Bug"])
        model.filter = BoardFilter(search: "task", priority: Priority.none, tag: "Bug")
        model.setTags("", for: key)
        try await expectSaved(model)
        #expect(model.filter == BoardFilter(search: "task", priority: Priority.none, tag: nil))
        #expect(cards(model) == [["t1", "t2", "t3"], [], []])
    }

    @Test("T04-65 The Tag filter stays when the person types the Tag again before the save")
    func tagIsTypedAgain() async throws {
        let model = try await makeTaggedModel(["t1": "Bug"])
        for text in ["Bu", "", "B", "Bug"] {
            model.setTags(text, for: key)
            #expect(model.filter.tag == "Bug")
        }
        try await expectSaved(model)
        #expect(model.filter.tag == "Bug")
    }

    @Test("T04-65 The Tag filter stays after a reload with an unsaved edit, and goes away after the save")
    func tagFilterDuringAReload() async throws {
        let model = try await makeTaggedModel(["t1": "Bug"])
        model.setTags("", for: key)
        await model.reload()
        #expect(model.hasUnsavedEdits)
        #expect(model.filter.tag == "Bug")
        try await expectSaved(model)
        #expect(model.filter.tag == nil)
    }

    @Test("T04-65 The Tag filter stays after a failed save, and goes away after the next good save")
    func tagFilterAfterAFailedSave() async throws {
        let model = try await makeTaggedModel(["t1": "Bug"])
        model.setTags("", for: key)
        board.setPermissions(0o444, of: path)
        await model.flush()
        board.setPermissions(0o644, of: path)
        try #require(model.saveError != nil)
        #expect(model.filter.tag == "Bug")
        try await expectSaved(model)
        #expect(model.filter.tag == nil)
    }

    @Test("T04-66 A second start keeps the page, the open Task and an unsaved edit", arguments: [
        Page.project("work"), .all,
    ])
    func secondStart(_ page: Page) async throws {
        let model = try await makeModel(board)
        board.write("work/project.md", "---\nname: Work\n---\n")
        write("w1", status: "To Do", order: "1000", in: "work")
        await model.reload()
        try #require(model.projects.map(\.id) == ["home", "work"])
        let open = TaskKey(project: "work", id: "w1")
        model.page = page
        model.openTask = open
        model.setTitle("Mine", for: open)

        await model.start()
        #expect(model.isStarted)
        #expect(model.page == page)
        #expect(model.openTask == open)
        #expect(model.tasks[open]?.title == "Mine")
        try await expectSaved(model)
        #expect(board.read("work/w1.md").contains("title: Mine\n"))
    }

    @Test("T04-67 After a reload and a save, a removed Task with only an unsaved position is not on the Board",
          arguments: [1, 2])
    func removedTaskWithAnUnsavedPosition(_ reloads: Int) async throws {
        let model = try await makeModel(board)
        let removed = TaskKey(project: "home", id: "d1")
        write("d1", status: "Done", order: nil)
        write("e1", status: "Done", order: nil)
        await model.reload()
        model.setStatus("Done", for: key)
        try #require(model.tasks[removed]?.order != nil)
        try FileManager.default.removeItem(at: board.root.appending(path: "home/d1.md"))
        for _ in 1...reloads { await model.reload() }

        await model.flush()
        #expect(board.names(in: "home") == ["e1.md", "project.md", "t1.md", "t2.md", "t3.md"])
        #expect(model.tasks[removed] == nil)
        #expect(cards(model) == [["t2", "t3"], [], ["e1", "t1"]])
        try await expectSaved(model)
    }

    @Test("T04-68 A deleted title comes back exactly, with all its spaces and line breaks", arguments: [
        ("\"Task  t1 \"", "Task  t1 "), ("\" Task t1\"", " Task t1"), ("\"A\\nB\"", "A\nB"),
        ("\"A\\n\\nB\\n\"", "A\n\nB\n"), ("\"A\\tB\"", "A\tB"),
    ], [[], ["Task"], ["Task", "T"]])
    func exactTitleComesBack(_ title: (line: String, value: String), _ letters: [String]) async throws {
        let model = try await makeModel(board)
        board.write(path, original.replacingOccurrences(of: "Task t1", with: title.line))
        await model.reload()
        try #require(model.tasks[key]?.title == title.value)
        let before = board.items()
        for text in letters { model.setTitle(text, for: key, first: title.value) }
        model.setTitle("", for: key, first: title.value)
        #expect(model.tasks[key]?.title == title.value)
        try await expectSaved(model)
        #expect(board.items() == before)

        model.setTitle("T", for: key, first: title.value)
        try await expectSaved(model)
        try #require(board.read(path).contains("title: T\n"))
        model.setTitle("", for: key, first: title.value)
        #expect(model.tasks[key]?.title == title.value)
        try await expectSaved(model)
        #expect(model.tasks[key]?.title == title.value)
    }

    private func modelWithDescription(_ text: String, disk: BoardDisk? = nil) async throws -> BoardModel {
        let model = try await makeModel(board, disk: disk)
        board.write(path, original + "\n" + text)
        await model.reload()
        try #require(model.tasks[key]?.description == text)
        return model
    }

    @Test("T13-14 A tick changes the Description and the file, and a second tick changes them back")
    func toggleChangesTheDescription() async throws {
        let model = try await modelWithDescription("- [ ] a")
        let before = board.read(path)
        model.toggleTaskItem(line: 0, text: "a", for: key)
        #expect(model.tasks[key]?.description == "- [x] a")
        try await expectSaved(model)
        #expect(board.read(path) == before.replacing("- [ ] a", with: "- [x] a"))

        model.toggleTaskItem(line: 0, text: "a", for: key)
        #expect(model.tasks[key]?.description == "- [ ] a")
        try await expectSaved(model)
        #expect(board.read(path) == before)
    }

    @Test("T13-14 A tick changes only its line of the file", arguments: [
        (2, "a", "- [ ] a\n- [ ] a\n- [ ] a\n", "- [ ] a\n- [ ] a\n- [x] a\n"),
        (3, "**b** 😀", "# T\n\n- p\n  - [x] **b** 😀\n\nEnd  \n\n", "# T\n\n- p\n  - [ ] **b** 😀\n\nEnd  \n\n"),
    ])
    func tickChangesOneLine(_ line: Int, _ text: String, _ old: String, _ new: String) async throws {
        let model = try await modelWithDescription(old)
        let before = board.read(path)
        model.toggleTaskItem(line: line, text: text, for: key)
        #expect(model.tasks[key]?.description == new)
        try await expectSaved(model)
        #expect(board.read(path) == before.replacing(old, with: new))
    }

    @Test("T13-15 A tick keeps the Windows line ends of the file")
    func tickKeepsWindowsLineEnds() async throws {
        let model = try await makeModel(board)
        let file = "---\r\ntitle: Task t1\r\nstatus: To Do\r\norder: 1000\r\n---\r\n\r\n- [ ] a\r\n- [ ] b\r\n\r\nEnd\r\n"
        board.write(path, file)
        await model.reload()
        model.toggleTaskItem(line: 1, text: "b", for: key)
        await model.flush()
        #expect(model.saveError == nil)
        #expect(Array(board.read(path).utf8) == Array(file.replacing("[ ] b", with: "[x] b").utf8))
    }

    @Test("T13-14 A tick for a different text, line or Task changes nothing", arguments: [
        (0, "b", "t1"), (1, "a", "t1"), (9, "a", "t1"), (-1, "a", "t1"), (2, "p", "t1"), (0, "", "t1"), (0, "a", "t2"), (0, "a", "gone"),
    ])
    func tickOfADifferentLine(_ line: Int, _ text: String, _ id: String) async throws {
        let model = try await modelWithDescription("- [ ] a\n- [ ] b\n- p\n")
        let tasks = model.tasks, before = board.items()
        model.toggleTaskItem(line: line, text: text, for: TaskKey(project: "home", id: id))
        #expect(model.tasks == tasks)
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        #expect(board.items() == before)
    }

    @Test("T13-14 A tick of the old page changes nothing after an Agent moved or changed the line", arguments: [
        "New\n\n- [ ] a\n- [ ] b\n", "- [ ] b\n- [ ] a\n", "- [ ] a and more\n", "- a\n", "```\n- [ ] a\n```\n", "",
    ])
    func tickAfterAnAgentMovedTheLine(_ text: String) async throws {
        let model = try await modelWithDescription("- [ ] a\n- [ ] b\n")
        board.write(path, original + "\n" + text)
        await model.reload()
        let tasks = model.tasks, before = board.items()
        model.toggleTaskItem(line: 0, text: "a", for: key)
        #expect(model.tasks == tasks)
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        #expect(board.items() == before)
    }

    @Test("T13-14 A tick after an Agent changed a different line keeps the text of the Agent")
    func tickKeepsTheTextOfAnAgent() async throws {
        let model = try await modelWithDescription("- [ ] a\n- [ ] b\n")
        board.write(path, original + "\n- [ ] a\n- [x] b\n\nAgent\n")
        await model.reload()
        model.toggleTaskItem(line: 0, text: "a", for: key)
        try await expectSaved(model)
        #expect(board.read(path) == original + "\n- [x] a\n- [x] b\n\nAgent\n")
    }

    @Test("T13-14 A tick that an Agent also made is no conflict")
    func sameTickOfAnAgent() async throws {
        let model = try await modelWithDescription("- [ ] a\n")
        board.write(path, original + "\n- [x] a\n")
        model.toggleTaskItem(line: 0, text: "a", for: key)
        try await expectSaved(model)
        #expect(board.read(path) == original + "\n- [x] a\n")
    }

    @Test("T13-14 A tick loses no text of an Agent that the app did not read yet")
    func tickBeforeTheAppReadsTheAgent() async throws {
        let model = try await modelWithDescription("- [ ] a\n")
        board.write(path, original + "\n- [ ] a\n\nAgent\n")
        let before = board.read(path)
        model.toggleTaskItem(line: 0, text: "a", for: key)
        await model.flush()
        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [.description])
        #expect(conflict.mine.description == "- [x] a\n")
        #expect(conflict.theirs.description == "- [ ] a\n\nAgent\n")
        #expect(board.read(path) == before)
    }

    @Test("T13-14 A tick changes nothing while the Description is in conflict, and works after the answer")
    func tickDuringAConflict() async throws {
        let model = try await modelWithDescription("- [ ] a\n")
        board.write(path, original + "\n- [ ] a\n- [ ] theirs\n")
        model.setDescription("- [ ] a\n- [ ] mine\n", for: key)
        await model.flush()
        let conflict = try #require(model.conflicts[key])
        try #require(conflict.fields == [.description])
        let tasks = model.tasks, before = board.items()
        model.toggleTaskItem(line: 0, text: "a", for: key)
        #expect(model.tasks == tasks)
        #expect(model.conflicts[key] == conflict)
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        #expect(board.items() == before)

        await model.resolve(key, choosing: [.description: .mine])
        model.toggleTaskItem(line: 0, text: "a", for: key)
        try await expectSaved(model)
        #expect(board.read(path) == original + "\n- [x] a\n- [ ] mine\n")
    }

    @Test("T13-14 A tick works while a different field is in conflict")
    func tickDuringAConflictOfTheTitle() async throws {
        let model = try await modelWithDescription("- [ ] a\n")
        board.write(path, original.replacing("Task t1", with: "Theirs") + "\n- [ ] a\n")
        model.setTitle("Mine", for: key)
        await model.flush()
        try #require(model.conflicts[key]?.fields == [.title])
        model.toggleTaskItem(line: 0, text: "a", for: key)
        #expect(model.tasks[key]?.description == "- [x] a\n")
        await model.flush()
        #expect(model.conflicts[key]?.fields == [.title])
        #expect(board.read(path) == original.replacing("Task t1", with: "Theirs") + "\n- [x] a\n")
    }

    @Test("T13-50 A tick of the old page keeps the tick that an Agent made on the same line", arguments: [
        ("- [ ] a\n", "- [x] a\n", false), ("- [x] a\n", "- [ ] a\n", true),
    ])
    func tickAfterTheSameTickOfAnAgent(_ old: String, _ new: String, _ done: Bool) async throws {
        let model = try await modelWithDescription(old)
        board.write(path, original + "\n" + new)
        await model.reload()
        let tasks = model.tasks, before = board.items()
        model.toggleTaskItem(line: 0, text: "a", done: done, for: key)
        #expect(model.tasks == tasks)
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        #expect(board.items() == before)
        model.toggleTaskItem(line: 0, text: "a", done: !done, for: key)
        try await expectSaved(model)
        #expect(board.read(path) == original + "\n" + old)
    }

    @Test("T13-14 A tick of a Task on its way to the Trash changes nothing")
    func tickDuringTheTrash() async throws {
        let trash = TestTrash(board)
        let model = try await modelWithDescription("- [ ] a\n", disk: trash.disk)
        let task = model.tasks[key]
        trash.hold()
        let running = Task { await model.trash(key) }
        let end = ContinuousClock.now + .seconds(10)
        while !trash.isBusy, .now < end { try await Task.sleep(for: .milliseconds(5)) }
        try #require(trash.isBusy)
        model.toggleTaskItem(line: 0, text: "a", for: key)
        #expect(model.tasks[key] == task)
        #expect(!model.hasUnsavedEdits)
        trash.release()
        await running.value
        #expect(trash.items.count == 1)
        let text = try trash.items.first.map { try String(contentsOf: $0, encoding: .utf8) }
        #expect(text == original + "\n- [ ] a\n")
    }
}
