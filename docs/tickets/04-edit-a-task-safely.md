# 04: Edit a task safely

**What to build:** The person opens a Task in the panel and edits its title, Status, Priority, Tags, Due Date, Reminder time and plain-text Description. A change that an Agent made to a different field stays.

**Blocked by:** 03: Create projects and tasks

**Status:** done

**Test cases:** [04-edit-a-task-safely](../../.claude/test-cases/04-edit-a-task-safely.md)

**Rules:** [CLAUDE.md](../../CLAUDE.md), [PLAN.md](../PLAN.md), [DESIGN.md](../DESIGN.md)

## Done when

- [x] The panel opens 704 points wide, and the person can change the width by mouse and by keyboard. The app remembers it
- [x] Each change is in the file in less than one second
- [x] A change to one field changes only its lines in the file. Unknown keys stay the same
- [x] When the person and an Agent change different fields, the file has both changes
- [x] When both change the same field, the app keeps the file as it is and does not lose the text of the person in memory
- [x] Text that the person types during a save is not lost
- [x] When the person opens a different Task with the focus in a field, the text goes to the first Task
- [x] An empty title is refused, and the last title stays
- [x] The app saves all changes before it closes, and it asks when a save fails
- [x] The app never overwrites a file that it cannot read

## Stages

Build the stages in order. In each stage the tester commits failing tests first, and the builder then makes them pass. Add the test case IDs to the names of the example tests.

### Stage 1: Merge two writers

**Files:**
- Create: `Sources/ChhokBoardKit/Storage/TaskMerge.swift`
- Test: `Tests/ChhokBoardKitTests/TaskMergeTests.swift`

**Interfaces:**
- Consumes: `BoardTask`
- Produces:

```swift
public enum TaskField: String, CaseIterable, Sendable { case title, status, priority, tags, due, order, checklist, description }
public struct MergeResult: Equatable, Sendable { public let merged: BoardTask; public let conflicts: [TaskField] }
public enum TaskMerge {
    public static func merge(base: BoardTask, mine: BoardTask, theirs: BoardTask) -> MergeResult
    public static func copy(_ field: TaskField, from source: BoardTask, to target: inout BoardTask)
}
```

- **Write the failing tests**

```swift
let base = BoardTask(id: "a", title: "Base", status: "To Do")

@Test func joinsDifferentFields() {
    var mine = base, theirs = base
    mine.title = "Mine"
    theirs.status = "In Progress"
    let result = TaskMerge.merge(base: base, mine: mine, theirs: theirs)
    #expect(result.merged.title == "Mine" && result.merged.status == "In Progress")
    #expect(result.conflicts.isEmpty)
}

@Test func reportsTheSameField() {
    var mine = base, theirs = base
    mine.description = "Mine"
    theirs.description = "Theirs"
    mine.tags = ["Bug"]
    let result = TaskMerge.merge(base: base, mine: mine, theirs: theirs)
    #expect(result.conflicts == [.description])
    #expect(result.merged.description == "Theirs" && result.merged.tags == ["Bug"])
}

@Test func equalChangesAreNoConflict() {
    var both = base
    both.title = "Same"
    #expect(TaskMerge.merge(base: base, mine: both, theirs: both).conflicts.isEmpty)
}

@Test func positionNeverAsks() {
    var mine = base, theirs = base
    mine.order = 1
    theirs.order = 2
    let result = TaskMerge.merge(base: base, mine: mine, theirs: theirs)
    #expect(result.conflicts.isEmpty && result.merged.order == 1)
}
```

- **Run `swift test --filter TaskMergeTests`.** Expected: FAIL.
- **Implement.** In a conflict, `merged` holds the value of `theirs`, because that value is on disk.
- **Run the test again.** Expected: PASS.

### Stage 2: Save with a merge

**Files:** change `Sources/ChhokBoardKit/Storage/BoardDisk.swift`. Test in `Tests/ChhokBoardKitTests/BoardDiskSaveTests.swift`.

**Interfaces produced:**

```swift
public struct TaskConflict: Equatable, Sendable {
    public let key: TaskKey, mine: BoardTask, theirs: BoardTask, fields: [TaskField]
    public let mineText: String
}
public struct SaveOutcome: Equatable, Sendable { public let task: BoardTask; public let conflict: TaskConflict? }
public func save(_ mine: BoardTask, base: BoardTask, in project: String) throws -> SaveOutcome
```

```swift
@Test func saveKeepsTheChangeOfAnAgent() async throws {
    let board = TemporaryBoard()
    let disk = BoardDisk(root: board.root)
    let project = try await disk.createProject(named: "Home", icon: "home", repository: nil)
    let base = try await disk.createTask(titled: "One", status: "To Do", order: 1000, in: project.id)
    board.write("home/\(base.id).md", board.read("home/\(base.id).md").replacingOccurrences(of: "To Do", with: "In Progress"))
    var mine = base
    mine.title = "Two"
    let outcome = try await disk.save(mine, base: base, in: project.id)
    #expect(outcome.conflict == nil)
    #expect(outcome.task.title == "Two" && outcome.task.status == "In Progress")
    #expect(board.read("home/\(base.id).md").contains("title: Two"))
}

@Test func conflictKeepsBothVersions() async throws {
    let board = TemporaryBoard()
    let disk = BoardDisk(root: board.root)
    let project = try await disk.createProject(named: "Home", icon: "home", repository: nil)
    let base = try await disk.createTask(titled: "One", status: "To Do", order: 1000, in: project.id)
    board.write("home/\(base.id).md", board.read("home/\(base.id).md") + "\nTheirs\n")
    var mine = base
    mine.description = "Mine\n"
    let conflict = try #require(try await disk.save(mine, base: base, in: project.id).conflict)
    #expect(conflict.fields == [.description])
    #expect(conflict.theirs.description == "Theirs\n")
    #expect(conflict.mineText.contains("Mine"))
    #expect(board.read("home/\(base.id).md").contains("Theirs"))
}

@Test func neverOverwritesABrokenFile() async throws {
    let board = TemporaryBoard()
    let disk = BoardDisk(root: board.root)
    let project = try await disk.createProject(named: "Home", icon: "home", repository: nil)
    let base = try await disk.createTask(titled: "One", status: "To Do", order: 1000, in: project.id)
    board.write("home/\(base.id).md", "broken")
    var mine = base
    mine.title = "Two"
    await #expect(throws: FormatError.missingHeader) { try await disk.save(mine, base: base, in: project.id) }
    #expect(board.read("home/\(base.id).md") == "broken")
}
```

- `save` reads the file again, decodes it as `theirs`, merges, and writes the merged Task over the text on disk. It writes nothing when the text does not change.
- When the file no longer exists, `save` writes `mine` as a new file.
- `mineText` is `mine` encoded over the text on disk.

### Stage 3: Edits in the model

**Files:** create `Sources/ChhokBoardKit/Model/BoardModel+Edit.swift`. Change `BoardModel.swift`.

**Interfaces produced, on `BoardModel`:** `public private(set) var conflicts: [TaskKey: TaskConflict]`, `public private(set) var saveError: String?`, `func edit(_ key: TaskKey, _ change: (inout BoardTask) -> Void)`, `func flush() async`. Tests use the save delay `.seconds(60)`.

```swift
@Test @MainActor func flushWritesAFreshEdit() async throws {
    let board = TemporaryBoard()
    let model = try await makeModel(board)
    model.edit(TaskKey(project: "home", id: "t1")) { $0.title = "New title" }
    #expect(!board.read("home/t1.md").contains("New title"))
    await model.flush()
    #expect(board.read("home/t1.md").contains("New title"))
}

@Test @MainActor func reloadKeepsAnUnsavedEditAndTakesOtherChanges() async throws {
    let board = TemporaryBoard()
    let model = try await makeModel(board)
    let key = TaskKey(project: "home", id: "t1")
    model.edit(key) { $0.title = "Mine" }
    board.write("home/t1.md", board.read("home/t1.md").replacingOccurrences(of: "status: To Do", with: "status: In Progress"))
    await model.reload()
    #expect(model.tasks[key]?.title == "Mine")
    await model.flush()
    #expect(model.tasks[key]?.title == "Mine" && model.tasks[key]?.status == "In Progress")
}
```

- `typingDuringASaveIsKept`: start `flush()` in a child task, change the Description at once, call `flush()` again, and check that the file has the last Description.
- Keep `drafts: [TaskKey: (base: BoardTask, mine: BoardTask)]`. `edit` stores the base only at the first change. `tasks` shows `mine` while a draft exists.
- After a save, compare the draft with the version that the save sent. When it is equal, remove the draft. When it is different, the new draft is `merge(base: sent, mine: draft, theirs: outcome.task)`, where the draft wins each conflict, and the new base is `outcome.task`.
- Run saves one after the other. `flush` waits until no draft remains or a save fails. A failed save keeps the draft and sets `saveError`.
- For a conflict, set `conflicts[key]` and keep it until ticket 10 adds the question. The panel shows the value on disk.

### Stage 4: Save before the app closes

**Files:** change `Sources/ChhokBoard/ChhokBoardApp.swift`.

- **Save before the app closes.** `applicationShouldTerminate` returns `.terminateLater`, calls `flush`, then replies. After 5 seconds or a `saveError`, ask `Close without saving?` with the buttons `Keep open` and `Close`.

### Stage 5: Panel and properties

**Files:**
- Create: `Sources/ChhokBoard/Views/TaskPanel.swift`, `Sources/ChhokBoard/Views/PropertyGrid.swift`, `Sources/ChhokBoard/Views/PanelGrip.swift`, `Sources/ChhokBoardKit/Model/Notice.swift`
- Modify: `Sources/ChhokBoard/Views/RootView.swift`, `Sources/ChhokBoardKit/Model/BoardModel+Edit.swift`
- Test: `Tests/ChhokBoardKitTests/TaskEditTests.swift`

**Interfaces:**
- Consumes: `BoardModel.edit`, `StatusColor`
- Produces:

```swift
public struct Notice: Identifiable, Sendable { public let id: UUID; public let text: String; public let undo: (@MainActor @Sendable () async -> Void)? }
```

  On `BoardModel`: `public var notice: Notice?`, `func setTitle(_ text: String, for key: TaskKey)`, `func setTags(_ text: String, for key: TaskKey)`, `func setDue(_ day: Day?, for key: TaskKey)`, `func setRemind(_ time: ClockTime, for key: TaskKey)`, `func setStatus(_ name: String, for key: TaskKey)`

- **Write the failing tests**

```swift
@Test @MainActor func fieldsAreClean() async throws {
    let board = TemporaryBoard()
    let model = try await makeModel(board)
    let key = TaskKey(project: "home", id: "t1")
    let title = model.tasks[key]?.title
    model.setTitle("   ", for: key)
    #expect(model.tasks[key]?.title == title)
    model.setTitle("One\nline", for: key)
    #expect(model.tasks[key]?.title == "One line")
    model.setTags(" Bug, design ,bug,, ", for: key)
    #expect(model.tasks[key]?.tags == ["Bug", "design"])
    model.setDue(Day("2026-12-25"), for: key)
    #expect(model.tasks[key]?.due?.remind == .morning)
}

```

- **Run `swift test --filter TaskEditTests`.** Expected: FAIL. Implement the functions. `setStatus` puts the Task at the end of the new column. Expected: PASS.
- **Build the panel** from `.detail` and `.props` in the prototype: path, Move to Trash, Close, title, Status, Priority, Due Date, Reminder and Tags. Reminder shows only with a Due Date. A click on the path shows the file in Finder.
- **Bind each field to the key that was open when the edit started.** Give the panel `.id(openTask)`, so that SwiftUI makes new fields for each Task.
- **Build the grip.** The panel is 704 points wide by default, at least 440, and leaves at least 320 points for the board. The width is in `UserDefaults`. In a window below 1180 points, the panel is on top of the board. With the focus on the grip, the arrow keys change the width by 24 points.
- **Show `notice`** at the bottom of the window for 6 seconds, with the button `Undo` when `undo` is set. VoiceOver reads the text.
- **Run `./build.sh` and `tools/snap.sh`.** Expected: the snapshots `task` and `task-narrow` look like the prototype.
