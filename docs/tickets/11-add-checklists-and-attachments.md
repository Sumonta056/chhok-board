# 11: Add checklists and attachments

**What to build:** The person adds small steps to a Task and stores images and files with it.

**Blocked by:** 07: Move tasks to the Trash with undo

**Status:** review

**Test cases:** [11-add-checklists-and-attachments](../../.claude/test-cases/11-add-checklists-and-attachments.md)

**Rules:** [CLAUDE.md](../../CLAUDE.md), [PLAN.md](../PLAN.md), [DESIGN.md](../DESIGN.md)

## Done when

- [ ] The person can add, edit, tick, reorder and remove a Checklist Item
- [ ] The card shows the number of done items and all items
- [ ] The person can choose an image, paste a screenshot, and drop a file from Finder
- [ ] The files are in the Central Folder, next to the Tasks of the Project
- [ ] Equal names and names with unsafe characters get a safe and unique name. Bangla names stay readable
- [ ] An image opens large with a click, and another file opens in its default app
- [ ] A removed Attachment goes to the Trash, and Undo brings it back

## Stages

Build the stages in order. In each stage the tester commits failing tests first, and the builder then makes them pass. Add the test case IDs to the names of the example tests.

### Stage 1: Attachments

**Files:**
- Modify: `Sources/ChhokBoardKit/Storage/BoardDisk.swift`
- Test: `Tests/ChhokBoardKitTests/AttachmentTests.swift`

**Interfaces:**
- Consumes: `Attachment`, `TaskKey`
- Produces, on `BoardDisk`: `public func attach(_ data: Data, named name: String, to key: TaskKey) throws -> Attachment` and `public func trashAttachment(_ name: String, of key: TaskKey) throws -> TrashedTask`

- **Write the failing test**

```swift
@Test func namesAreSafeAndUnique() async throws {
    let board = TemporaryBoard()
    let disk = BoardDisk(root: board.root)
    let project = try await disk.createProject(named: "Home", icon: "home", repository: nil)
    let task = try await disk.createTask(titled: "One", status: "To Do", order: nil, in: project.id)
    let key = TaskKey(project: project.id, id: task.id)
    let names = ["Screen shot (1).png", "Screen shot (1).png", "../../evil.png", ".png", "ছবি.png"]
    var saved: [String] = []
    for name in names { saved.append(try await disk.attach(Data([1]), named: name, to: key).name) }
    #expect(saved == ["Screen-shot-1.png", "Screen-shot-1-2.png", "evil.png", "screenshot.png", "ছবি.png"])
    #expect(try await disk.load().attachments[key]?.count == 5)
}
```

- **Run `swift test --filter AttachmentTests`.** Expected: FAIL.
- **Implement.** Use only the last path component. Change each run of characters that are not letters, marks, digits, `_` or `-` to `-`. Compare names without case, because the macOS file system ignores case.
- **Run the test again.** Expected: PASS.

### Stage 2: Checklist and Attachments

**Files:**
- Create: `Sources/ChhokBoard/Views/ChecklistView.swift`, `Sources/ChhokBoard/Views/AttachmentGrid.swift`, `Sources/ChhokBoard/Views/ImageZoom.swift`
- Modify: `Sources/ChhokBoardKit/Model/BoardModel+Attachments.swift`
- Test: `Tests/ChhokBoardKitTests/TaskEditTests.swift`

**Interfaces:**
- Consumes: `BoardDisk.attach`, `BoardDisk.trashAttachment`, `BoardDisk.restore`
- Produces, on `BoardModel`: `func attach(_ data: Data, named name: String, to key: TaskKey) async -> Attachment?` and `func removeAttachment(_ name: String, from key: TaskKey) async`

- **Write the failing test `removedAttachmentComesBack`.** Attach `a.png`, remove it, expect an empty list and the notice `Attachment moved to the Trash`, call `undo`, and expect the list `a.png`. Run it, implement, and run it again. Expected: PASS.
- **Build the checklist.** A check box and an editable text for each item. Return in the last field adds an item. Delete in an empty item removes it. The person can drag an item to a new position.
- **Build the Attachments.** Two columns. The person can choose files, drop files from Finder, or paste. `Add image` accepts images, and a drop accepts all files. An image opens large with a click. Another file opens in its default app. A pasted image without a name becomes `screenshot.png`.
- **Convert a pasted TIFF image to PNG** with `NSBitmapImageRep`, because macOS often puts TIFF data on the clipboard.
- **Test by hand.** Paste a screenshot from Control-Shift-Command-4, and drop one PDF file from Finder. Expected: both files are in `attachments/<id>/`.
