import ChhokBoardKit
import Foundation
import Testing

private let example = """
---
id: k7m2
title: Restore a task from the Trash
status: To Do
priority: high
tags: [Files]
due: 2026-12-25
remind: 09:00
order: 1000
checklist:
  - "[ ] Find the original folder"
  - "[x] Handle a folder that no longer exists"
---

Put the file back in its **Project** folder.

![The dropped card](attachments/k7m2/drop-bug.png)

"""

private let handmade = """
---
# written by the person
id: 'k7m2' # the file name
title:  "Old title"  # short
status: 'To Do' # first
priority: High # ask again
tags: [ Files ,  'UI' ] # two
due: "2026-12-25" # holiday
remind: 9:05 # early
order: 1000.0 # top
checklist: # steps
  - [ ] One
  # the next one is done
  - '[x] Two'
  - Three
owner:   me
notes: |
  first
    # second
---

One\r
Two
---
  Three\r

"""

private let small = "---\nid: k7m2\ntitle: A\nstatus: To Do\nowner: me\n---\n\nBody\n"

struct TaskChange: Sendable, CustomTestStringConvertible {
    let key: String
    let apply: @Sendable (inout BoardTask) -> Void
    var testDescription: String { key }
}

@Suite struct TaskFileTests {
    private func bytes(_ text: String) -> [UInt8] {
        Array(text.utf8)
    }

    private func lines(_ text: String) -> [String] {
        text.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false).map { String(Substring($0)) }
    }

    private func windows(_ text: String) -> String {
        lines(text).joined(separator: "\r\n")
    }

    private func decode(_ text: String) throws(FormatError) -> BoardTask {
        try TaskFile.decode(text, id: "k7m2", defaultStatus: "To Do")
    }

    private func decode(header: String) throws(FormatError) -> BoardTask {
        try decode("---\nid: k7m2\ntitle: A\nstatus: To Do\n\(header)\n---\n")
    }

    @Test("All fields of the example are read")
    func readsTheExample() throws {
        let task = try decode(example)
        #expect(task.id == "k7m2")
        #expect(task.title == "Restore a task from the Trash")
        #expect(task.status == "To Do")
        #expect(task.priority == .high)
        #expect(task.tags == ["Files"])
        #expect(task.due == Due(day: try #require(Day("2026-12-25")), remind: .morning))
        #expect(task.order == 1000)
        #expect(task.checklist == [
            ChecklistItem(text: "Find the original folder", done: false),
            ChecklistItem(text: "Handle a folder that no longer exists", done: true),
        ])
        #expect(task.description == "Put the file back in its **Project** folder.\n\n![The dropped card](attachments/k7m2/drop-bug.png)\n")
    }

    @Test("T01-02 T01-03 T01-04 A save without a change is the same byte for byte", arguments: [
        example,
        handmade,
        small,
        "\u{FEFF}" + example,
        example.replacingOccurrences(of: "\n", with: "\r\n"),
        "---\nid: k7m2\ntitle: A\nstatus: To Do\npriority: none\ntags: []\nchecklist: []\n---\n\nBody",
        "---\nid: k7m2\ntitle: A\nstatus: To Do\ntags:\n    - Files\n    - 'UI'\n---\nBody without an empty line\n",
        "---\nid: k7m2\ntitle: \u{09DC} \u{09A1}\u{09BC}\nstatus: To Do\n---\n\n\u{09DC} \u{09A1}\u{09BC}\n",
    ])
    func unchangedTaskIsTheSame(_ text: String) throws {
        #expect(try bytes(TaskFile.encode(decode(text), over: text)) == bytes(text))
    }

    @Test("T01-02 T01-03 One changed field changes only its own line", arguments: [
        TaskChange(key: "title") { $0.title = "New title" },
        TaskChange(key: "status") { $0.status = "In Progress" },
        TaskChange(key: "priority") { $0.priority = .low },
        TaskChange(key: "tags") { $0.tags = ["Files", "Board"] },
        TaskChange(key: "due") { $0.due = Due(day: Day("2027-01-02")!, remind: ClockTime("9:05")!) },
        TaskChange(key: "remind") { $0.due = Due(day: Day("2026-12-25")!, remind: ClockTime("14:30")!) },
        TaskChange(key: "order") { $0.order = 2000 },
    ])
    func changesOneLineForOneField(_ change: TaskChange) throws {
        var task = try decode(handmade)
        change.apply(&task)
        let written = try TaskFile.encode(task, over: handmade)
        #expect(try decode(written) == task)
        let before = lines(handmade)
        let after = lines(written)
        try #require(after.count == before.count)
        let changed = before.indices.filter { before[$0] != after[$0] }
        #expect(changed.map { before[$0].prefix { $0 != ":" } } == [change.key[...]])
    }

    @Test("T01-02 A changed Status is the only difference in the example")
    func changesOnlyTheStatus() throws {
        let source = example.replacingOccurrences(of: "order: 1000", with: "order: 1000\nowner: me")
        var task = try decode(source)
        task.status = "In Progress"
        #expect(try TaskFile.encode(task, over: source) == source.replacingOccurrences(of: "status: To Do", with: "status: In Progress"))
    }

    @Test("T01-02 A ticked Checklist Item changes only its line")
    func ticksAnItem() throws {
        var task = try decode(example)
        task.checklist[0].done = true
        #expect(try TaskFile.encode(task, over: example) == example.replacingOccurrences(of: "[ ] Find", with: "[x] Find"))
    }

    @Test("T01-02 T01-03 A changed checklist leaves all text around it")
    func changesOnlyTheChecklist() throws {
        var task = try decode(handmade)
        task.checklist[2].done = true
        task.checklist.append(ChecklistItem(text: "Four", done: false))
        let written = try TaskFile.encode(task, over: handmade)
        #expect(try decode(written) == task)
        let before = lines(handmade)
        let after = lines(written)
        #expect(after.prefix { !$0.hasPrefix("checklist:") } == before.prefix { !$0.hasPrefix("checklist:") })
        #expect(after.drop { !$0.hasPrefix("owner:") } == before.drop { !$0.hasPrefix("owner:") })
        #expect(written.contains("# the next one is done"))
    }

    @Test("T01-02 T01-03 A changed Description leaves the header")
    func changesOnlyTheDescription() throws {
        var task = try decode(handmade)
        task.description = "New text\n---\nmore\n"
        let written = try TaskFile.encode(task, over: handmade)
        let header = try #require(handmade.range(of: "\n---\n\n"))
        #expect(bytes(written) == bytes(handmade[..<header.upperBound] + "New text\n---\nmore\n"))
    }

    @Test("T01-02 A cleared field is empty after the save", arguments: [
        TaskChange(key: "priority") { $0.priority = .none },
        TaskChange(key: "tags") { $0.tags = [] },
        TaskChange(key: "due") { $0.due = nil },
        TaskChange(key: "order") { $0.order = nil },
        TaskChange(key: "checklist") { $0.checklist = [] },
    ])
    func clearsAField(_ change: TaskChange) throws {
        let source = example.replacingOccurrences(of: "order: 1000", with: "order: 1000\nowner: me # note")
        var task = try decode(source)
        change.apply(&task)
        let written = try TaskFile.encode(task, over: source)
        #expect(try decode(written) == task)
        let own = ["due": ["due:", "remind:"], "checklist": ["checklist:", "  - "]][change.key] ?? [change.key + ":"]
        let others = { (text: String) in
            self.lines(text).filter { line in !own.contains { line.hasPrefix($0) } }
        }
        #expect(others(written) == others(source))
    }

    @Test("T01-02 New fields are added and the old lines stay")
    func addsFields() throws {
        var task = try decode(small)
        task.priority = .urgent
        task.tags = ["Files", "a, b"]
        task.due = Due(day: try #require(Day("2026-12-25")), remind: try #require(ClockTime("14:30")))
        task.order = 1500.5
        task.checklist = [ChecklistItem(text: "One", done: true)]
        let written = try TaskFile.encode(task, over: small)
        #expect(try decode(written) == task)
        #expect(written.hasPrefix("---\nid: k7m2\ntitle: A\nstatus: To Do\nowner: me\n"))
        #expect(written.hasSuffix("\n---\n\nBody\n"))
    }

    @Test("T01-02 A new Status is saved when the file had no Status")
    func savesAStatusThatWasMissing() throws {
        let source = "---\nid: k7m2\ntitle: A\n---\n\nBody\n"
        var task = try decode(source)
        task.status = "Done"
        #expect(try decode(TaskFile.encode(task, over: source)).status == "Done")
    }

    @Test("T01-04 A file with Windows line ends gives the same Task")
    func readsWindowsLineEnds() throws {
        #expect(try decode(windows(example)) == decode(example))
    }

    @Test("T01-04 A save keeps the Windows line ends")
    func keepsWindowsLineEnds() throws {
        var task = try decode(windows(example))
        task.status = "Done"
        task.checklist[0].done = true
        task.description = "One\n\nTwo\n"
        let header = try #require(example.range(of: "\n---\n\n"))
        let expected = (example[..<header.upperBound] + "One\n\nTwo\n")
            .replacingOccurrences(of: "status: To Do", with: "status: Done")
            .replacingOccurrences(of: "[ ] Find", with: "[x] Find")
        #expect(try bytes(TaskFile.encode(task, over: windows(example))) == bytes(windows(expected)))
    }

    @Test("T01-10 A file with only a header has an empty Description", arguments: [
        "---\nid: k7m2\ntitle: A\nstatus: To Do\n---\n",
        "---\nid: k7m2\ntitle: A\nstatus: To Do\n---",
        "---\nid: k7m2\ntitle: A\nstatus: To Do\n---\n\n",
    ])
    func readsAnEmptyDescription(_ text: String) throws {
        let task = try decode(text)
        #expect(task.description == "")
        #expect(try TaskFile.encode(task, over: text) == text)
    }

    @Test("T01-10 An empty file is an error")
    func refusesAnEmptyFile() {
        #expect(throws: FormatError.missingHeader) { try decode("") }
    }

    @Test("T01-14 Priority is read without case", arguments: [
        ("High", Priority.high), ("high", .high), ("URGENT", .urgent), ("Normal", .normal), ("low", .low), ("None", .none),
    ])
    func readsPriority(_ text: String, _ expected: Priority) throws {
        #expect(try decode(header: "priority: \(text)").priority == expected)
    }

    @Test("T01-14 An unknown Priority names the key")
    func refusesAnUnknownPriority() {
        #expect(throws: FormatError.badValue(key: "priority", value: "soon")) { try decode(header: "priority: soon") }
    }

    @Test("T01-15 A wrong Due Date names the key and the value", arguments: ["tomorrow", "2026-02-30", "25/12/2026"])
    func refusesAWrongDueDate(_ value: String) {
        #expect(throws: FormatError.badValue(key: "due", value: value)) { try decode(header: "due: \(value)") }
    }

    @Test("T01-14 T01-15 T01-16 T01-20 A file that cannot be read is not written", arguments: [
        ("---\ntitle: A\npriority: soon\n---\n", FormatError.badValue(key: "priority", value: "soon")),
        ("---\ntitle: A\ndue: tomorrow\n---\n", .badValue(key: "due", value: "tomorrow")),
        ("---\ntitle: A\norder: first\n---\n", .badValue(key: "order", value: "first")),
        ("---\nstatus: To Do\n---\n", .missingKey("title")),
        ("---\ntitle: A\n", .unclosedHeader),
        ("Only text\n", .missingHeader),
    ])
    func doesNotWriteOverABrokenFile(_ text: String, _ error: FormatError) {
        let task = BoardTask(id: "k7m2", title: "A", status: "To Do")
        #expect(throws: error) { try TaskFile.encode(task, over: text) }
    }

    @Test("T01-16 A missing title names the key", arguments: ["---\nstatus: To Do\n---\n", "---\n---\n\ntitle: A\n"])
    func refusesAMissingTitle(_ text: String) {
        #expect(throws: FormatError.missingKey("title")) { try decode(text) }
    }

    @Test("T01-17 The file name wins over the header ID")
    func fileNameWins() throws {
        let source = handmade.replacingOccurrences(of: "'k7m2'", with: "z9z9")
        let task = try decode(source)
        #expect(task.id == "k7m2")
        let before = lines(source)
        let after = lines(try TaskFile.encode(task, over: source))
        try #require(after.count == before.count)
        #expect(before.indices.filter { before[$0] != after[$0] } == [2])
        #expect(after[2].hasPrefix("id: k7m2"))
    }

    @Test("T01-18 A file with only a title gets the defaults")
    func fillsDefaults() throws {
        let task = try TaskFile.decode("---\ntitle: Small\n---\n", id: "a1b2", defaultStatus: "Ideas")
        #expect(task.id == "a1b2")
        #expect(task.title == "Small")
        #expect(task.status == "Ideas")
        #expect(task.priority == .none)
        #expect(task.tags == [])
        #expect(task.due == nil)
        #expect(task.order == nil)
        #expect(task.checklist == [])
        #expect(task.description == "")
    }

    @Test("T01-18 A Due Date without a time gets 09:00, and a new date adds no time")
    func fillsTheDefaultTime() throws {
        let source = "---\nid: k7m2\ntitle: A\nstatus: To Do\ndue: 2026-12-25\n---\n"
        var task = try decode(source)
        #expect(task.due == Due(day: try #require(Day("2026-12-25")), remind: .morning))
        task.due?.day = try #require(Day("2027-01-02"))
        #expect(try TaskFile.encode(task, over: source) == source.replacingOccurrences(of: "2026-12-25", with: "2027-01-02"))
    }

    @Test("T01-18 A new file has the keys in the order of the example")
    func writesANewFile() throws {
        #expect(try TaskFile.encode(decode(example), over: nil) == example)
    }

    @Test("T01-18 A new file leaves out empty values")
    func leavesOutEmptyValues() throws {
        let task = BoardTask(id: "a1b2", title: "Small", status: "Ideas")
        #expect(try TaskFile.encode(task, over: nil) == "---\nid: a1b2\ntitle: Small\nstatus: Ideas\n---\n")
    }

    @Test("T01-02 T01-19 A new file gives the same Task when it is read")
    func readsWhatItWrites() throws {
        var task = BoardTask(id: "k7m2", title: "Fix: the \"#1\" ছক", status: "[x] Odd: status")
        task.priority = .low
        task.tags = ["a, b", "#c", "ছক"]
        task.due = Due(day: try #require(Day("2026-12-25")), remind: try #require(ClockTime("00:00")))
        task.order = -1500.5
        task.checklist = [
            ChecklistItem(text: "[x] Box in the text", done: false),
            ChecklistItem(text: "Quote \" and: colon # sign", done: true),
        ]
        task.description = "First\n---\ntitle: not a key\n"
        #expect(try decode(TaskFile.encode(task, over: nil)) == task)
    }

    @Test("T01-19 An entry without a box is not done", arguments: [
        ("Plain text", "Plain text", false),
        ("\"Plain text\"", "Plain text", false),
        ("Write [x] in the text", "Write [x] in the text", false),
        ("[ ] Open", "Open", false),
        ("[x] Closed", "Closed", true),
        ("\"[ ] Open\"", "Open", false),
        ("'[x] Closed'", "Closed", true),
    ])
    func readsChecklistEntries(_ entry: String, _ text: String, _ done: Bool) throws {
        #expect(try decode(header: "checklist:\n  - \(entry)").checklist == [ChecklistItem(text: text, done: done)])
    }

    @Test("T01-20 Order is read as a number", arguments: [
        ("1000", 1000), ("1500.5", 1500.5), ("1000.0", 1000), ("0", 0), ("-1000", -1000),
    ])
    func readsOrder(_ text: String, _ expected: Double) throws {
        #expect(try decode(header: "order: \(text)").order == expected)
    }

    @Test("T01-20 An order that is not a number is refused", arguments: ["nan", "NaN", "first", "10 00"])
    func refusesAWrongOrder(_ value: String) {
        #expect(throws: FormatError.badValue(key: "order", value: value)) { try decode(header: "order: \(value)") }
    }

    @Test("T01-20 A whole order is written without a decimal point", arguments: [
        (2000, "2000"), (1500.5, "1500.5"), (0, "0"), (1000000, "1000000"),
    ])
    func writesOrder(_ order: Double, _ text: String) throws {
        var task = try decode(example)
        task.order = order
        #expect(try TaskFile.encode(task, over: example) == example.replacingOccurrences(of: "order: 1000", with: "order: \(text)"))
    }
}
