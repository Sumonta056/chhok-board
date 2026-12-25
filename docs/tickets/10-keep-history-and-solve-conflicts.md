# 10: Keep history and solve conflicts

**What to build:** The Central Folder has an automatic local git history. When the person and an Agent change the same field, the app shows both versions and asks.

**Blocked by:** 05: Show agent changes live

**Status:** todo

**Test cases:** [10-keep-history-and-solve-conflicts](../../.claude/test-cases/10-keep-history-and-solve-conflicts.md)

**Rules:** [CLAUDE.md](../../CLAUDE.md), [PLAN.md](../PLAN.md), [DESIGN.md](../DESIGN.md)

## Done when

- [ ] The app commits changes in the Central Folder after five seconds without a change
- [ ] The commits work when the person uses commit signing or global git hooks
- [ ] The history works when a parent folder is also a git repository
- [ ] A conflict shows on the card and in the panel, and the person can compare both versions
- [ ] The history has both versions as soon as the conflict starts, also when the app closes before the answer
- [ ] The fields in the conflict are locked until the person answers. Other fields stay open
- [ ] A change that an Agent makes while the question is open does not get lost
- [ ] A git error does not stop the person from work on the Board

## Stages

Build the stages in order. In each stage the tester commits failing tests first, and the builder then makes them pass. Add the test case IDs to the names of the example tests.

### Stage 0: No lost write of an Agent

The review of ticket 05 found this defect in the code of ticket 04. `BoardDisk.save` reads the file, merges, and then writes. When an Agent writes between the read and the write, its change is lost with no message. In a test with aimed writes, 16 of 200 were lost.

- Read the file again directly before the write. When it changed, merge again.
- Add 2 test cases to the test case file. An Agent writes a different field between the read and the write: both changes are in the file. An Agent writes the same field: a conflict shows, and no text is lost.
- Decide these points from the review of ticket 09, and add a test case for each one: the person and an Agent both move a Task to the new name of a renamed Status (now a false conflict), a rename of a Status that stops halfway, and a Task without the key `status` after a remove.
- After a rename of a Status, a conflict in `status` must show the new name.
- Add a test for a fix of ticket 09 that has none: an Agent repairs a broken file with a new title while the trash starts and breaks it again, and the order of the Task changes during the trash. After `Undo` and a repair, the title of the Agent stays.
- Known limits to look at again: quit with a broken file after a rename or a remove of a Status, and a typed name in the project settings that is not sent before quit.

### Stage 1: Git history

**Files:** create `Sources/ChhokBoardKit/Storage/GitHistory.swift`. Test in `Tests/ChhokBoardKitTests/GitHistoryTests.swift`.

**Interfaces produced:**

```swift
public enum GitError: Error, Equatable, Sendable { case failed(String) }
public actor GitHistory {
    public init(root: URL)
    public func commitAll(_ message: String) throws
    public func record(_ text: String, at path: String, message: String) throws
}
```

`record` puts a version in the history that is not on disk.

```swift
@Test func recordsAVersionThatIsNotOnDisk() async throws {
    let board = TemporaryBoard()
    let history = GitHistory(root: board.root)
    board.write("home/a.md", "theirs")
    try await history.commitAll("Save")
    try await history.record("mine", at: "home/a.md", message: "Keep your version")
    try await history.commitAll("Save")
    #expect(board.read("home/a.md") == "theirs")
    #expect(try git(board.root, "log", "--format=%s", "--", "home/a.md") == "Save\nKeep your version\nSave")
    #expect(try git(board.root, "show", "HEAD~1:home/a.md") == "mine")
}

@Test func ignoresGlobalGitSettings() async throws {
    let board = TemporaryBoard()
    board.write("a.md", "one")
    let history = GitHistory(root: board.root)
    try await history.commitAll("First")
    _ = try git(board.root, "config", "commit.gpgsign", "true")
    _ = try git(board.root, "config", "core.hooksPath", "/nonexistent")
    board.write("a.md", "two")
    try await history.commitAll("Second")
    try await history.commitAll("Nothing changed")
    #expect(try git(board.root, "log", "--format=%s") == "Second\nFirst")
}
```

- Write the test helper `git(_ root: URL, _ arguments: String...) throws -> String`. It returns the output without the last line break.
- **Implement `GitHistory`** with `Process` and `/usr/bin/git`.
  - Run every command with `-C <root> -c commit.gpgsign=false -c core.hooksPath=/dev/null -c user.name=Chhok Board -c user.email=chhok-board@localhost`.
  - Run `git init` when `<root>/.git` does not exist, also when a parent folder is a repository.
  - `commitAll` runs `add -A`, then `diff --cached --quiet`, and commits only after exit code 1.
  - `record` uses a temporary `GIT_INDEX_FILE`: `read-tree HEAD`, `hash-object -w --stdin`, `update-index --add --cacheinfo`, `write-tree`, `commit-tree -p HEAD`, `update-ref HEAD`.
  - Read the output pipe before you wait for the process, so that a large output cannot block it.

### Stage 2: History in the model

**Files:** create `Sources/ChhokBoardKit/Model/BoardModel+History.swift`.

- For a conflict, call `history.commitAll`, then `history.record(conflict.mineText, at: "<project>/<id>.md", message: "Keep your version of <title>")`.
- Commit with the message `Update board` when no file changed for 5 seconds. `flush` does not commit.
- A `GitError` goes to a notice one time in each session. It never stops a save.

### Stage 3: Conflict question

**Files:**
- Create: `Sources/ChhokBoard/Views/ConflictSheet.swift`
- Modify: `Sources/ChhokBoardKit/Model/BoardModel+Conflict.swift`
- Test: `Tests/ChhokBoardKitTests/ConflictTests.swift`

**Interfaces:**
- Consumes: `TaskConflict`, `TaskMerge.copy`
- Produces, on `BoardModel`: `public enum Side: Sendable { case mine, theirs }` and `func resolve(_ key: TaskKey, choosing choices: [TaskField: Side]) async`

- **Write the failing test**

```swift
@Test @MainActor func aLaterAgentChangeStays() async throws {
    let board = TemporaryBoard()
    let model = try await makeModel(board)
    let key = TaskKey(project: "home", id: "t1")
    model.edit(key) { $0.description = "Mine\n" }
    board.write("home/t1.md", board.read("home/t1.md") + "\nTheirs\n")
    await model.flush()
    #expect(model.conflicts[key]?.fields == [.description])
    board.write("home/t1.md", board.read("home/t1.md").replacingOccurrences(of: "status: To Do", with: "status: In Progress"))
    await model.resolve(key, choosing: [.description: .mine])
    #expect(model.conflicts[key] == nil)
    #expect(board.read("home/t1.md").contains("Mine"))
    #expect(board.read("home/t1.md").contains("status: In Progress"))
}
```

  Add `choosingTheirsWritesNothing` and `bothVersionsAreInTheHistory`. The second one uses a real `GitHistory` and checks with `git log -p` that `Mine` and `Theirs` are both there.

- **Run `swift test --filter ConflictTests`.** Expected: FAIL.
- **Implement `resolve`.** Load the Task, use `edit` to copy each field with the choice `.mine` from `conflict.mine`, remove the conflict, and call `flush`.
- **Build the banner and the sheet** as in the prototype. The banner text is `You and an agent changed the description`, and its button is `Compare versions`. The sheet title is `Which description do you want to keep?`, and the two sides are `Your version` and `Version on disk`. With two or more fields, show one row for each field. The app does not know which Agent wrote the file, so do not show a name.
- **Lock the fields in the conflict** in the panel until the person answers. Other fields stay open.
- **Run `swift test` and `tools/snap.sh`.** Expected: PASS, and the snapshot `conflict` is correct.
