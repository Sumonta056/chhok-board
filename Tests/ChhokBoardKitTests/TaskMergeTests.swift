import ChhokBoardKit
import Testing

struct FieldEdit: Sendable, CustomTestStringConvertible {
    let field: TaskField
    let mine: @Sendable (inout BoardTask) -> Void
    let theirs: @Sendable (inout BoardTask) -> Void

    var testDescription: String { field.rawValue }
}

struct EditPair: Sendable, CustomTestStringConvertible {
    let mine: FieldEdit
    let theirs: FieldEdit

    var testDescription: String { "mine \(mine.field.rawValue), theirs \(theirs.field.rawValue)" }
}

private let base = {
    var task = BoardTask(id: "a", title: "Base", status: "To Do")
    task.priority = .normal
    task.tags = ["Files"]
    task.due = due("2026-12-25", "09:00")
    task.order = 1000
    task.checklist = [ChecklistItem(text: "One", done: false)]
    task.description = "Base\n"
    return task
}()

private let edits = [
    FieldEdit(field: .title, mine: { $0.title = "Mine" }, theirs: { $0.title = "Theirs" }),
    FieldEdit(field: .status, mine: { $0.status = "In Progress" }, theirs: { $0.status = "Done" }),
    FieldEdit(field: .priority, mine: { $0.priority = .urgent }, theirs: { $0.priority = .low }),
    FieldEdit(field: .tags, mine: { $0.tags = ["Files", "Bug"] }, theirs: { $0.tags = ["Design"] }),
    FieldEdit(
        field: .due, mine: { $0.due = due("2026-12-26", "09:00") }, theirs: { $0.due = due("2026-12-31", "17:30") }
    ),
    FieldEdit(field: .order, mine: { $0.order = 1 }, theirs: { $0.order = 2 }),
    FieldEdit(
        field: .checklist,
        mine: { $0.checklist = [ChecklistItem(text: "One", done: true)] },
        theirs: { $0.checklist.append(ChecklistItem(text: "Two", done: false)) }
    ),
    FieldEdit(field: .description, mine: { $0.description = "Mine\n" }, theirs: { $0.description = "Theirs\n" }),
]

private let clears = [
    FieldEdit(field: .priority, mine: { $0.priority = .none }, theirs: { $0.priority = .low }),
    FieldEdit(field: .tags, mine: { $0.tags = [] }, theirs: { $0.tags = ["Design"] }),
    FieldEdit(field: .due, mine: { $0.due = nil }, theirs: { $0.due = due("2026-12-31", "17:30") }),
    FieldEdit(field: .checklist, mine: { $0.checklist = [] }, theirs: { $0.checklist[0].done = true }),
    FieldEdit(field: .description, mine: { $0.description = "" }, theirs: { $0.description = "Theirs\n" }),
]

private let clearOrder = FieldEdit(field: .order, mine: { $0.order = nil }, theirs: { $0.order = 2 })

private let pairs = edits.flatMap { mine in
    edits.filter { $0.field != mine.field }.map { EditPair(mine: mine, theirs: $0) }
}

private func due(_ day: String, _ time: String) -> Due {
    Due(day: Day(day)!, remind: ClockTime(time)!)
}

private func changed(_ task: BoardTask, _ changes: (inout BoardTask) -> Void...) -> BoardTask {
    var task = task
    for change in changes { change(&task) }
    return task
}

struct TaskMergeTests {
    @Test("T04-01 Changes to two different fields both stay", arguments: pairs)
    func joinsDifferentFields(_ pair: EditPair) {
        let result = TaskMerge.merge(
            base: base, mine: changed(base, pair.mine.mine), theirs: changed(base, pair.theirs.theirs)
        )
        #expect(result.merged == changed(base, pair.mine.mine, pair.theirs.theirs))
        #expect(result.conflicts.isEmpty)
    }

    @Test("T04-01 A change on only one side stays", arguments: edits + clears + [clearOrder])
    func keepsAChangeOfOneSide(_ edit: FieldEdit) {
        for change in [edit.mine, edit.theirs] {
            let task = changed(base, change)
            for (mine, theirs) in [(task, base), (base, task)] {
                let result = TaskMerge.merge(base: base, mine: mine, theirs: theirs)
                #expect(result.conflicts.isEmpty)
                #expect(result.merged == task)
            }
        }
    }

    @Test("T04-02 A different value for the same field is a conflict, and the disk value stays")
    func reportsTheSameField() {
        let mine = changed(base) { $0.description = "Mine\n" }
        let theirs = changed(base) { $0.description = "Theirs\n" }
        let result = TaskMerge.merge(base: base, mine: mine, theirs: theirs)
        #expect(result.conflicts == [.description])
        #expect(result.merged == theirs)
    }

    @Test("T04-02 A cleared field against a changed field is a conflict", arguments: clears)
    func reportsAClearedField(_ edit: FieldEdit) {
        let cleared = changed(base, edit.mine)
        let other = changed(base, edit.theirs)
        for (mine, theirs) in [(cleared, other), (other, cleared)] {
            let result = TaskMerge.merge(base: base, mine: mine, theirs: theirs)
            #expect(result.conflicts == [edit.field])
            #expect(result.merged == theirs)
        }
    }

    @Test("T04-03 Equal changes are no conflict", arguments: edits + clears + [clearOrder])
    func equalChangesAreNoConflict(_ edit: FieldEdit) {
        let both = changed(base, edit.mine)
        let result = TaskMerge.merge(base: base, mine: both, theirs: both)
        #expect(result.conflicts.isEmpty)
        #expect(result.merged == both)
    }

    @Test("T04-04 The position of the person wins without a question", arguments: [
        (1000, 1, 2), (nil, 1, 2), (1000, nil, 2), (1000, 1, nil),
    ] as [(Double?, Double?, Double?)])
    func positionNeverAsks(_ old: Double?, _ mine: Double?, _ theirs: Double?) {
        let result = TaskMerge.merge(
            base: changed(base) { $0.order = old },
            mine: changed(base) { $0.order = mine },
            theirs: changed(base) { $0.order = theirs }
        )
        #expect(result.conflicts.isEmpty)
        #expect(result.merged == changed(base) { $0.order = mine })
    }

    @Test("T04-05 A conflict in one field reports that field, and only the position never asks", arguments: edits)
    func reportsTheCorrectField(_ edit: FieldEdit) {
        let mine = changed(base, edit.mine)
        let theirs = changed(base, edit.theirs)
        let result = TaskMerge.merge(base: base, mine: mine, theirs: theirs)
        #expect(result.conflicts == (edit.field == .order ? [] : [edit.field]))
        #expect(result.merged == (edit.field == .order ? mine : theirs))
    }

    @Test("T04-05 The edits of these tests cover all eight fields")
    func coversAllFields() {
        #expect(edits.map(\.field) == TaskField.allCases)
        #expect(TaskField.allCases.count == 8)
    }

    @Test("T04-05 A copy changes only the named field", arguments: edits + clears + [clearOrder])
    func copiesOneField(_ edit: FieldEdit) {
        let source = edits.reduce(base) { changed($0, $1.theirs) }
        var target = base
        TaskMerge.copy(edit.field, from: changed(source, edit.mine), to: &target)
        #expect(target == changed(base, edit.mine))
    }

    @Test("T04-06 Two conflicts are reported, and a third change of each side is saved")
    func keepsAThirdChange() {
        let mine = changed(base) {
            $0.title = "Mine"
            $0.description = "Mine\n"
            $0.tags = ["Bug"]
        }
        let theirs = changed(base) {
            $0.title = "Theirs"
            $0.description = "Theirs\n"
            $0.status = "Done"
        }
        let result = TaskMerge.merge(base: base, mine: mine, theirs: theirs)
        #expect(result.conflicts.count == 2)
        #expect(Set(result.conflicts) == [.title, .description])
        #expect(result.merged == changed(theirs) { $0.tags = ["Bug"] })
    }

    @Test("T04-31 A changed Due Date against a changed Reminder time is a conflict, and the disk value stays")
    func reportsTheDueDateAgainstTheReminderTime() {
        let mine = changed(base) { $0.due = due("2026-12-26", "09:00") }
        let theirs = changed(base) { $0.due = due("2026-12-25", "17:30") }
        let result = TaskMerge.merge(base: base, mine: mine, theirs: theirs)
        #expect(result.conflicts == [.due])
        #expect(result.merged == theirs)
    }

    @Test("T04-32 Changes to different checklist entries are a conflict, and the disk value stays")
    func reportsDifferentChecklistEntries() {
        let old = changed(base) { $0.checklist.append(ChecklistItem(text: "Two", done: false)) }
        let mine = changed(old) { $0.checklist[0].done = true }
        let theirs = changed(old) { $0.checklist[1].done = true }
        let result = TaskMerge.merge(base: old, mine: mine, theirs: theirs)
        #expect(result.conflicts == [.checklist])
        #expect(result.merged == theirs)
    }

    @Test("T04-33 Changes to all fields report seven fields in sequence, and the position of the person wins")
    func reportsAllFieldsInSequence() {
        let mine = edits.reduce(base) { changed($0, $1.mine) }
        let theirs = edits.reduce(base) { changed($0, $1.theirs) }
        let result = TaskMerge.merge(base: base, mine: mine, theirs: theirs)
        #expect(result.conflicts == [.title, .status, .priority, .tags, .due, .checklist, .description])
        #expect(result.merged == changed(theirs) { $0.order = mine.order })
    }
}
