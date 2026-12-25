# 09: Change projects and statuses

**What to build:** The person changes the name, the icon, the Linked Repository and the Statuses of a Project.

**Blocked by:** 04: Edit a task safely

**Status:** review

**Test cases:** [09-change-projects-and-statuses](../../.claude/test-cases/09-change-projects-and-statuses.md)

**Rules:** [CLAUDE.md](../../CLAUDE.md), [PLAN.md](../PLAN.md), [DESIGN.md](../DESIGN.md)

## Done when

- [ ] The person can select one of 12 icons, and the sidebar shows it
- [ ] The person can add, rename, reorder, recolor, close and remove a Status
- [ ] A new Status gets its own color
- [ ] After a rename, all Tasks with that Status have the new name, also Tasks with an unsaved edit
- [ ] The app asks for a new Status before it removes one that has Tasks
- [ ] A Project always keeps one open Status and one closed Status
- [ ] Empty names, equal names and names with `|` are refused with a clear sentence
- [ ] When the app stops during a rename, the same rename can finish the work

## Stages

Build the stages in order. In each stage the tester commits failing tests first, and the builder then makes them pass. Add the test case IDs to the names of the example tests.

### Stage 1: Status changes on disk

**Files:** change `BoardDisk.swift`. Test in `Tests/ChhokBoardKitTests/BoardDiskStatusTests.swift`.

**Interfaces produced, on `BoardDisk`:** `func save(_ project: BoardProject) throws`, `func renameStatus(_ old: String, to new: String, in project: String) throws`, `func removeStatus(_ name: String, movingTasksTo other: String, in project: String) throws`

```swift
@Test func statusChangesReachTheTasks() async throws {
    let board = TemporaryBoard()
    let disk = BoardDisk(root: board.root)
    let project = try await disk.createProject(named: "Home", icon: "home", repository: nil)
    let task = try await disk.createTask(titled: "One", status: "To Do", order: nil, in: project.id)
    try await disk.renameStatus("To Do", to: "Next", in: project.id)
    #expect(try await disk.load().tasks[TaskKey(project: "home", id: task.id)]?.status == "Next")
    try await disk.removeStatus("Next", movingTasksTo: "In Progress", in: project.id)
    let snapshot = try await disk.load()
    #expect(snapshot.tasks[TaskKey(project: "home", id: task.id)]?.status == "In Progress")
    #expect(snapshot.projects[0].statuses.map(\.name) == ["In Progress", "Done"])
}
```

- `renameStatus` writes the Task files first and `project.md` last. A repeated call after a crash then completes the work.

### Stage 2: Project settings

**Files:**
- Create: `Sources/ChhokBoard/Views/ProjectSettingsSheet.swift`, `Sources/ChhokBoard/Views/IconPicker.swift`
- Modify: `Sources/ChhokBoardKit/Model/BoardModel+Statuses.swift`
- Test: `Tests/ChhokBoardKitTests/BoardModelTests.swift`

**Interfaces:**
- Consumes: `BoardProject` Status functions, `BoardDisk.renameStatus`, `BoardDisk.removeStatus`
- Produces, on `BoardModel`: `func editProject(_ id: String, _ change: (inout BoardProject) throws -> Void) async throws`, `func renameStatus(_ old: String, to new: String, in project: String) async throws`, `func removeStatus(_ name: String, movingTasksTo other: String, in project: String) async throws`

- **Write the failing test `renameStatusKeepsUnsavedEdits`.** Edit the title of `t1`, rename `To Do` to `Next`, call `flush`, and expect that the file has the new title and `status: Next`. Run it. Expected: FAIL.
- **Implement.** Each function calls `flush` first and `reload` last. Run the test. Expected: PASS.
- **Build the icon picker.** A click on the icon in the toolbar opens a popover with the 12 icons, six in each row.
- **Build the settings sheet** with the name, the Linked Repository and the Status list. In the list, the person can add, rename, reorder, recolor, close and remove a Status. When a Status with Tasks is removed, ask `Move 3 tasks to` with a list of the other Statuses. Show each `StatusError` as one sentence below the list, for example `A project needs one closed status`.
- **Add the button `Add status`** after the last column of the board.
- **Run `swift test`, `./build.sh` and `tools/snap.sh`.** Expected: PASS, and the snapshots `project-settings` and `icon-picker` are correct.
