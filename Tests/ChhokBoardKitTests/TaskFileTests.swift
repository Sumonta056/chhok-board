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

    private func isBadValue(_ error: any Error, of key: String) -> Bool {
        guard case .badValue(key, _) = error as? FormatError else { return false }
        return true
    }

    private func exampleLines(without prefixes: [String]) -> String {
        lines(example).filter { line in !prefixes.contains { line.hasPrefix($0) } }.joined(separator: "\n")
    }

    @Test("T01-60 A key without a value is the same as a missing key", arguments: [
        "due:", "priority:", "order:", "remind:", "tags:", "checklist:", "due: # later",
    ])
    func readsAnEmptyKey(_ line: String) throws {
        let source = "---\nid: k7m2\ntitle: A\nstatus: To Do\n\(line)\nowner: me\n---\n\nBody\n"
        var task = try decode(source)
        #expect(try task == decode(small))
        #expect(try TaskFile.encode(task, over: source) == source)
        task.title = "B"
        #expect(try TaskFile.encode(task, over: source) == source.replacingOccurrences(of: "title: A", with: "title: B"))
    }

    @Test("T01-60 An empty reminder with a Due Date is 09:00")
    func readsAnEmptyReminder() throws {
        let task = try decode(header: "due: 2026-12-25\nremind:")
        #expect(task.due == Due(day: try #require(Day("2026-12-25")), remind: .morning))
    }

    @Test("T01-60 T01-62 T01-74 An empty Status is the default, and a save writes the Status", arguments: [
        "status:", "status: \"\"", "status: '  '",
    ])
    func readsAnEmptyStatus(_ line: String) throws {
        let source = "---\nid: k7m2\ntitle: A\n\(line)\nowner: me\n---\n\nBody\n"
        var task = try TaskFile.decode(source, id: "k7m2", defaultStatus: "Ideas")
        #expect(task.status == "Ideas")
        #expect(try TaskFile.encode(task, over: source) == source.replacingOccurrences(of: line, with: "status: Ideas"))
        task.status = "Done"
        #expect(try TaskFile.encode(task, over: source) == source.replacingOccurrences(of: line, with: "status: Done"))
    }

    @Test("T01-61 An empty title is a missing title", arguments: ["title:", "title: \"\"", "title: '  '", "title: # note"])
    func refusesAnEmptyTitle(_ line: String) {
        #expect(throws: FormatError.missingKey("title")) { try decode("---\nid: k7m2\n\(line)\nstatus: To Do\n---\n") }
    }

    @Test("T01-63 Tags as plain text are split on commas", arguments: [
        ("Files", ["Files"]), ("Files, UI", ["Files", "UI"]), ("Files,UI", ["Files", "UI"]), ("[\"Files, UI\"]", ["Files, UI"]),
    ])
    func readsTagsAsText(_ text: String, _ expected: [String]) throws {
        let source = small.replacingOccurrences(of: "owner: me", with: "tags: \(text)")
        let task = try decode(source)
        #expect(task.tags == expected)
        #expect(try TaskFile.encode(task, over: source) == source)
    }

    @Test("T01-63 A checklist as plain text is one item")
    func readsAChecklistAsText() throws {
        #expect(try decode(header: "checklist: One, two").checklist == [ChecklistItem(text: "One, two", done: false)])
    }

    @Test("T01-64 A wrong reminder with a Due Date names the key and the value")
    func refusesAWrongReminder() {
        #expect(throws: FormatError.badValue(key: "remind", value: "25:00")) {
            try decode(header: "due: 2026-12-25\nremind: 25:00")
        }
    }

    @Test("T01-64 A reminder without a Due Date is ignored and stays", arguments: ["25:00", "14:30"])
    func ignoresAReminderWithoutADueDate(_ time: String) throws {
        let source = small.replacingOccurrences(of: "owner: me", with: "remind: \(time)")
        var task = try decode(source)
        #expect(task.due == nil)
        task.title = "B"
        #expect(try TaskFile.encode(task, over: source) == source.replacingOccurrences(of: "title: A", with: "title: B"))
    }

    @Test("T01-64 A new Due Date does not take an old reminder from the file", arguments: ["25:00", "14:30"])
    func replacesAnOldReminder(_ time: String) throws {
        let source = small.replacingOccurrences(of: "owner: me", with: "remind: \(time)")
        var task = try decode(source)
        task.due = Due(day: try #require(Day("2026-12-25")), remind: .morning)
        #expect(try decode(TaskFile.encode(task, over: source)) == task)
    }

    @Test("T01-65 A removed Due Date takes the reminder with it")
    func removesTheDueDate() throws {
        var task = try decode(example)
        task.due = nil
        #expect(try TaskFile.encode(task, over: example) == exampleLines(without: ["due:", "remind:"]))
    }

    @Test("T01-66 A field that goes back to its default loses its key", arguments: [
        TaskChange(key: "priority") { $0.priority = .none },
        TaskChange(key: "tags") { $0.tags = [] },
        TaskChange(key: "order") { $0.order = nil },
        TaskChange(key: "checklist") { $0.checklist = [] },
    ])
    func removesAClearedKey(_ change: TaskChange) throws {
        var task = try decode(example)
        change.apply(&task)
        let own = change.key == "checklist" ? ["checklist:", "  - "] : [change.key + ":"]
        #expect(try TaskFile.encode(task, over: example) == exampleLines(without: own))
    }

    @Test("T01-67 An order without a decimal value is refused", arguments: ["inf", "-inf", "infinity", "1e999", "0x10"])
    func refusesAnEndlessOrder(_ value: String) {
        #expect(throws: FormatError.badValue(key: "order", value: value)) { try decode(header: "order: \(value)") }
    }

    @Test("T01-68 A very large or small order is the same after a save", arguments: [
        1e20, -1e20, 1e15, 9_223_372_036_854_775_808, 1e300, 0.1, 1e-7,
    ])
    func keepsAnExtremeOrder(_ order: Double) throws {
        var task = try decode(example)
        task.order = order
        let written = try TaskFile.encode(task, over: example)
        #expect(try decode(written).order == order)
        #expect(try TaskFile.encode(task, over: written) == written)
    }

    @Test("T01-68 Order 1e20 is read, and a save keeps its text")
    func readsALargeOrder() throws {
        let source = example.replacingOccurrences(of: "order: 1000", with: "order: 1e20")
        let task = try decode(source)
        #expect(task.order == 1e20)
        #expect(try TaskFile.encode(task, over: source) == source)
    }

    @Test("T01-69 A box with a capital X is done and stays until the checklist changes")
    func readsACapitalBox() throws {
        let source = example.replacingOccurrences(of: "\"[x] Handle", with: "\"[X] Handle")
        var task = try decode(source)
        #expect(try task == decode(example))
        task.status = "Done"
        #expect(try TaskFile.encode(task, over: source) == source.replacingOccurrences(of: "status: To Do", with: "status: Done"))
        task.checklist[0].done = true
        #expect(try decode(TaskFile.encode(task, over: source)) == task)
        #expect(try decode(header: "checklist:\n  - [X] One").checklist == [ChecklistItem(text: "One", done: true)])
    }

    @Test("T01-70 A box without text is an item with empty text", arguments: [
        ("[ ]", false), ("[x]", true), ("\"[ ]\"", false), ("\"[x]\"", true), ("\"[ ] \"", false),
    ])
    func readsABoxWithoutText(_ entry: String, _ done: Bool) throws {
        var task = try decode(header: "checklist:\n  - \(entry)")
        #expect(task.checklist == [ChecklistItem(text: "", done: done)])
        task.checklist.append(ChecklistItem(text: "", done: !done))
        #expect(try decode(TaskFile.encode(task, over: small)) == task)
    }

    @Test("T01-71 A list for a key with one value names the key and the entries", arguments: [
        "title", "status", "priority", "due", "remind", "order",
    ], ["[a, b]", "\n  - a\n  - b"])
    func refusesAList(_ key: String, _ list: String) {
        let others = ["title: A", "due: 2026-12-25"].filter { !$0.hasPrefix(key) }
        let text = "---\n" + (others + ["\(key): \(list)"]).joined(separator: "\n") + "\n---\n"
        #expect(throws: FormatError.badValue(key: key, value: "a, b")) { try decode(text) }
    }

    @Test("T01-72 T01-73 A YAML form that the app does not know is refused and not written over", arguments: [
        ("title", ">\n  Long\n  text"), ("title", "|\n  Long"), ("title", ">-\n  Long"), ("title", ">"),
        ("title", "One\n  two"), ("title", "{a: b}"), ("title", "&name A"),
        ("status", ">\n  To Do"), ("priority", "{a: b}"), ("due", "|\n  2026-12-25"),
        ("remind", ">\n  09:00"), ("order", "&top 1000"),
        ("tags", "{a: b}"), ("tags", "[Files"), ("tags", "Files,\n  UI"), ("tags", "\n  - name: a\n    color: b"),
        ("checklist", "\n  - text: One\n    done: true"), ("checklist", "{a: b}"), ("checklist", "|\n  One"),
    ])
    func refusesUnknownForms(_ key: String, _ value: String) {
        let others = ["title: A", "status: To Do", "due: 2026-12-25"].filter { !$0.hasPrefix(key) }
        let text = "---\n" + (others + ["\(key): \(value)"]).joined(separator: "\n") + "\n---\n"
        #expect { try decode(text) } throws: { isBadValue($0, of: key) }
        let task = BoardTask(id: "k7m2", title: "New", status: "Done")
        #expect { try TaskFile.encode(task, over: text) } throws: { isBadValue($0, of: key) }
    }

    @Test("T01-72 A title in quotes on one line can have any text", arguments: [
        ("\"> more\"", "> more"), ("'>'", ">"), ("\"| a\"", "| a"), ("'{a: b}'", "{a: b}"), ("\"&name A\"", "&name A"),
        ("\"[a, b]\"", "[a, b]"), ("\">\\n  Long\"", ">\n  Long"),
    ])
    func readsAQuotedTitle(_ text: String, _ expected: String) throws {
        let source = small.replacingOccurrences(of: "title: A", with: "title: \(text)")
        let task = try decode(source)
        #expect(task.title == expected)
        #expect(try TaskFile.encode(task, over: source) == source)
    }

    @Test("T01-73 Unknown keys can have any YAML form")
    func keepsUnknownForms() throws {
        let source = small.replacingOccurrences(
            of: "owner: me", with: "owner: {a: b}\nlinks:\n  - name: a\n    url: b\nnote: >\n  Long\n  text\nref: &x 1"
        )
        var task = try decode(source)
        task.title = "B"
        #expect(try TaskFile.encode(task, over: source) == source.replacingOccurrences(of: "title: A", with: "title: B"))
    }

    @Test("T01-74 A save adds a missing Status and no ID", arguments: ["A", "B"])
    func addsOnlyTheMissingStatus(_ title: String) throws {
        let source = "---\ntitle: A\nowner: me # note\n---\n\nBody\n"
        var task = try TaskFile.decode(source, id: "k7m2", defaultStatus: "Ideas")
        task.title = title
        let written = try TaskFile.encode(task, over: source)
        #expect(lines(written).filter { $0.hasPrefix("status:") } == ["status: Ideas"])
        #expect(lines(written).filter { !$0.hasPrefix("status:") } == lines(source.replacingOccurrences(of: "title: A", with: "title: \(title)")))
    }

    @Test("T01-125 A Task with escapes from an Agent loads, and a save keeps its lines")
    func readsEscapesFromAnAgent() throws {
        let source = #"""
        ---
        id: k7m2
        title: "\u099b\u0995 \u2014 \ud83d\ude00"
        status: "To\u0020Do"
        tags: ["\u0995", "a\/b"]
        checklist:
          - "[x] caf\u00E9"
          - "[ ] \u0995 \u2014 \U0001F600"
          - "\u005bx] Three"
        owner: "\u0995"
        ---

        """#
        var task = try decode(source)
        #expect(task.title == "ছক — 😀")
        #expect(task.status == "To Do")
        #expect(task.tags == ["ক", "a/b"])
        #expect(task.checklist == [
            ChecklistItem(text: "caf\u{E9}", done: true),
            ChecklistItem(text: "ক — 😀", done: false),
            ChecklistItem(text: "Three", done: true),
        ])
        #expect(bytes(try TaskFile.encode(task, over: source)) == bytes(source))
        task.priority = .high
        let written = try TaskFile.encode(task, over: source)
        #expect(lines(written).filter { $0 != "priority: high" } == lines(source))
        try #require(task.checklist.count == 3)
        task.checklist[1].done = true
        #expect(try decode(TaskFile.encode(task, over: source)) == task)
    }

    @Test("T01-126 A Checklist Item in quotes that cannot be read is refused and not written over", arguments: brokenQuotes)
    func refusesBrokenQuotesInTheChecklist(_ entry: String) {
        expectRefusal("checklist", "\n  - One\n  - \(entry)")
    }

    @Test("T01-126 A Tag or a title in quotes that cannot be read is refused and not written over", arguments: brokenQuotes)
    func refusesBrokenQuotesInOtherKeys(_ entry: String) {
        expectRefusal("tags", "\n  - One\n  - \(entry)")
        expectRefusal("title", entry)
    }

    @Test("T01-127 A Checklist Item with keys on one line is refused and not written over", arguments: [
        "{text: One, done: true}", "{ text: One }", "{}", "{text: One, done: true} # note", "{text: One",
    ])
    func refusesKeysOnOneLine(_ entry: String) {
        expectRefusal("checklist", "\n  - \(entry)")
        expectRefusal("checklist", "\n  - \"[ ] One\"\n  - \(entry)\n  - Two")
    }

    @Test("T01-127 A brace in quotes or inside a Checklist Item is plain text", arguments: [
        ("\"{text: One}\"", "{text: One}"), ("'{a}'", "{a}"), ("One {a}", "One {a}"), ("[ ] {a: b}", "{a: b}"),
    ])
    func readsABraceAsText(_ entry: String, _ expected: String) throws {
        #expect(try decode(header: "checklist:\n  - \(entry)").checklist == [ChecklistItem(text: expected, done: false)])
    }

    @Test("T01-128 A number sign in a Checklist Item stays after a tick of another item")
    func keepsANumberSignInAnItem() throws {
        let source = "---\ntitle: A\nstatus: To Do\nchecklist:\n  - [ ] Fix bug #12 now\n  - [x] Fix bug #13\n  - Two # note\n---\n"
        var task = try decode(source)
        #expect(task.checklist == [
            ChecklistItem(text: "Fix bug #12 now", done: false),
            ChecklistItem(text: "Fix bug #13", done: true),
            ChecklistItem(text: "Two", done: false),
        ])
        #expect(try TaskFile.encode(task, over: source) == source)
        try #require(task.checklist.count == 3)
        task.checklist[2].done = true
        let again = try decode(TaskFile.encode(task, over: source))
        #expect(again.checklist == task.checklist)
        #expect(again.checklist.first?.text == "Fix bug #12 now")
    }

    @Test("T01-130 A Checklist Item with a key and a value in quotes is refused and not written over", arguments: [
        "text: \"Fix bug #12 now\"", "text: 'Fix bug #12 now'", "text: \"One\" # note", "text: \"One", "due date: \"One\"",
    ])
    func refusesAKeyWithQuotes(_ entry: String) {
        expectRefusal("checklist", "\n  - \(entry)")
        expectRefusal("checklist", "\n  - \"[ ] One\"\n  - \(entry)\n  - Two")
    }

    @Test("T01-130 A colon or a quote in a Checklist Item is plain text", arguments: [
        ("Fix login: check it", "Fix login: check it"), ("Fix: the \"big\" bug", "Fix: the \"big\" bug"),
        ("Fix the \"big\" bug", "Fix the \"big\" bug"), ("Fix: it: \"now\"", "Fix: it: \"now\""),
        ("Fix:\"now\"", "Fix:\"now\""), ("Fix it # text: \"now\"", "Fix it"), ("'text: \"One\"'", "text: \"One\""),
    ])
    func readsAColonAsText(_ entry: String, _ expected: String) throws {
        let source = "---\ntitle: A\nstatus: To Do\nchecklist:\n  - \(entry)\n  - Two\n---\n"
        var task = try decode(source)
        #expect(task.checklist.map(\.text) == [expected, "Two"])
        #expect(try TaskFile.encode(task, over: source) == source)
        task.checklist.append(ChecklistItem(text: "Three", done: true))
        #expect(try decode(TaskFile.encode(task, over: source)).checklist == task.checklist)
    }

    @Test("T01-132 A Checklist Item with a part in quotes stays after a tick of another item", arguments: [
        #"Fix: "Save" button does nothing"#, "Rename: 'Done' to 'Closed'",
    ])
    func keepsAPartInQuotes(_ entry: String) throws {
        let source = "---\ntitle: A\nstatus: To Do\nchecklist:\n  - \(entry)\n  - Two\n---\n"
        var task = try decode(source)
        #expect(task.checklist.map(\.text) == [entry, "Two"])
        #expect(try TaskFile.encode(task, over: source) == source)
        try #require(task.checklist.count == 2)
        task.checklist[1].done = true
        #expect(try decode(TaskFile.encode(task, over: source)).checklist == [
            ChecklistItem(text: entry, done: false), ChecklistItem(text: "Two", done: true),
        ])
    }

    @Test("T01-133 A Checklist Item that would lose its text after a number sign is refused and not written over", arguments: [
        #"text:  "Fix bug #12 now""#, #"Fix: "Save #12" button"#,
    ])
    func refusesTextThatANumberSignCuts(_ entry: String) {
        expectRefusal("checklist", "\n  - \(entry)\n  - Two")
    }

    private func expectRefusal(_ key: String, _ value: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let others = ["title: A", "status: To Do"].filter { !$0.hasPrefix(key) }
        let text = "---\n" + (others + ["\(key): \(value)"]).joined(separator: "\n") + "\n---\n"
        #expect(sourceLocation: sourceLocation) { try decode(text) } throws: { isBadValue($0, of: key) }
        let task = BoardTask(id: "k7m2", title: "New", status: "Done")
        #expect(sourceLocation: sourceLocation) { try TaskFile.encode(task, over: text) } throws: { isBadValue($0, of: key) }
    }

    @Test("An empty ID line stays at a save", arguments: ["id:", "id: \"\"", "id: # note"])
    func keepsAnEmptyID(_ line: String) throws {
        let source = small.replacingOccurrences(of: "id: k7m2", with: line)
        var task = try decode(source)
        #expect(try TaskFile.encode(task, over: source) == source)
        task.title = "B"
        #expect(try TaskFile.encode(task, over: source) == source.replacingOccurrences(of: "title: A", with: "title: B"))
    }

    @Test("A title with text after the closing quote and Tags in two levels are refused")
    func refusesTextThatWouldBeLost() {
        expectRefusal("title", "\"A\" b")
        expectRefusal("tags", "\n  - a\n    - b")
    }
}
