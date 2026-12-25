# 07: Move tasks to the Trash with undo

**What to build:** The person deletes a Task. The Task goes to the macOS Trash, and Undo brings it back.

**Blocked by:** 04: Edit a task safely

**Status:** review

**Test cases:** [07-move-tasks-to-the-trash-with-undo](../../.claude/test-cases/07-move-tasks-to-the-trash-with-undo.md)

**Rules:** [CLAUDE.md](../../CLAUDE.md), [PLAN.md](../PLAN.md), [DESIGN.md](../DESIGN.md)

## Done when

- [ ] The Task file and its Attachments go to the Trash
- [ ] A message offers Undo for six seconds
- [ ] Undo restores the Task with its last edit and opens it
- [ ] A deleted Task does not come back because of a late save
- [ ] When a new file with the same ID exists, Undo does not overwrite it, and the app says that the Task is in the Trash
- [ ] Command-Delete deletes text in a text field and moves the Task to the Trash in all other places

## Stages

Build the stages in order. In each stage the tester commits failing tests first, and the builder then makes them pass. Add the test case IDs to the names of the example tests.

### Stage 1: Trash on disk

**Files:** change `BoardDisk.swift`. Test in `Tests/ChhokBoardKitTests/BoardDiskTrashTests.swift`.

**Interfaces produced:**

```swift
public struct TrashedTask: Sendable { public let key: TaskKey; let moved: [(from: URL, to: URL)] }
public func trash(_ key: TaskKey) throws -> TrashedTask
public func restore(_ trashed: TrashedTask) throws
```

- `trashAndRestore`: put a Task with one Attachment in the Trash, check that both are gone from the folder, restore, and check that `load()` equals the first snapshot. The test uses the real macOS Trash and removes its own item by restoring it.
- `trash` uses `FileManager.trashItem` for the file and for `attachments/<id>`. `restore` throws when a file with that name exists again.

### Stage 2: Trash and undo

**Files:**
- Modify: `Sources/ChhokBoardKit/Model/BoardModel+Trash.swift`, `Sources/ChhokBoard/Views/TaskPanel.swift`, `Sources/ChhokBoard/ChhokBoardApp.swift`
- Test: `Tests/ChhokBoardKitTests/TaskEditTests.swift`

**Interfaces:**
- Consumes: `BoardDisk.trash`, `BoardDisk.restore`
- Produces, on `BoardModel`: `func trash(_ key: TaskKey) async`

- **Write the failing tests.** `trashThenUndo`: edit the title of `t1`, trash it, expect that the file is gone and the notice is `Task moved to the Trash`, call `undo`, and expect the file with the edited title and the Task open. `undoDoesNotOverwrite`: trash `t1`, write a new `home/t1.md`, call `undo`, and expect that the new file stays and the notice is `The task could not be restored. It is in the Trash.`
- **Run them.** Expected: FAIL. Implement `trash` with `flush` first, so that no later save writes the file again. Expected: PASS.
- **Add the menu item `Move to Trash`** with Command-Delete. It is off while a text field has the focus, because Command-Delete deletes text there.
- **Run `swift test`.** Expected: PASS.
