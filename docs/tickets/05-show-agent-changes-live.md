# 05: Show agent changes live

**What to build:** An Agent creates or changes a file, and the open Board shows it without a restart. The app also explains files that it cannot use.

**Blocked by:** 04: Edit a task safely

**Status:** review

**Test cases:** [05-show-agent-changes-live](../../.claude/test-cases/05-show-agent-changes-live.md)

**Rules:** [CLAUDE.md](../../CLAUDE.md), [PLAN.md](../PLAN.md), [DESIGN.md](../DESIGN.md)

## Done when

- [ ] A new, changed or removed file shows on the Board in less than two seconds
- [ ] This also works for programs that save with a temporary file and a rename
- [ ] A reload does not remove an edit that is not saved yet, and it does not move the cursor
- [ ] The sidebar shows the number of files with a problem. The list gives the path, the reason and a way to open Finder
- [ ] A Task with an unknown Status shows in the first column with a notice, and its file does not change
- [ ] When an Agent removes the open Task, the panel closes with a message
- [ ] When an Agent removes a Task that has an unsaved edit, the app writes the file again

## Stages

Build the stages in order. In each stage the tester commits failing tests first, and the builder then makes them pass. Add the test case IDs to the names of the example tests.

### Stage 1: Folder watch

**Files:** create `Sources/ChhokBoardKit/Storage/FolderWatcher.swift`. Test in `Tests/ChhokBoardKitTests/FolderWatcherTests.swift`.

**Interface produced:** `public enum FolderWatcher { public static func changes(in root: URL) -> AsyncStream<Void> }`

```swift
@Test(.timeLimit(.minutes(1))) func reportsAnAtomicSave() async throws {
    let board = TemporaryBoard()
    board.write("home/a.md", "one")
    var changes = FolderWatcher.changes(in: board.root).makeAsyncIterator()
    try await Task.sleep(for: .milliseconds(300))
    try Data("two".utf8).write(to: board.root.appending(path: "home/a.md"), options: .atomic)
    #expect(await changes.next() != nil)
}
```

- **Implement `FolderWatcher`** with `FSEventStreamCreate`, the flags `kFSEventStreamCreateFlagFileEvents` and `kFSEventStreamCreateFlagNoDefer`, and a latency of 0.2 seconds. Ignore events that are only in `.git`. Use `.bufferingNewest(1)`. Stop the stream in `onTermination`.

### Stage 2: Reload and removed Tasks

**Files:** create `Sources/ChhokBoardKit/Model/BoardModel+Watch.swift`. Change `BoardModel.swift`.

```swift
@Test @MainActor func unknownStatusShowsFirstAndStaysInTheFile() async throws {
    let board = TemporaryBoard()
    let model = try await makeModel(board)
    board.write("home/t1.md", "---\ntitle: Odd\nstatus: Waiting\n---\n")
    await model.reload()
    #expect(model.columns(of: "home")[0].tasks.contains { $0.id == "t1" })
    #expect(model.hasUnknownStatus(TaskKey(project: "home", id: "t1")))
    await model.flush()
    #expect(board.read("home/t1.md").contains("Waiting"))
}
```

```swift
@Test @MainActor func aDeletedOpenTaskCloses() async throws {
    let board = TemporaryBoard()
    let model = try await makeModel(board)
    model.openTask = TaskKey(project: "home", id: "t1")
    try FileManager.default.removeItem(at: board.root.appending(path: "home/t1.md"))
    await model.reload()
    #expect(model.openTask == nil)
    #expect(model.notice?.text == "The file of this task was removed")
}
```

- `start` watches the folder and calls `reload` for each change. Run one reload at a time, and run one more when a change came during a reload.
- A Task with an unsaved edit stays open when its file is removed. The next save writes the file again.

### Stage 3: Problem list

**Files:** create `Sources/ChhokBoard/Views/ProblemList.swift`. Change `Sidebar.swift` and `CardView.swift`.

- With `problems`, show a line at the bottom of the sidebar, `1 file has a problem`. It opens a list with the path, the message and `Show in Finder`.
- A card with an unknown Status shows `Unknown status: <name>`.
