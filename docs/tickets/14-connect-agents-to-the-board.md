# 14: Connect agents to the board

**What to build:** An Agent in a Linked Repository finds the correct Project and follows the rules of the Board. The person decides which files get a note.

**Blocked by:** 09: Change projects and statuses

**Status:** review

**Test cases:** [14-connect-agents-to-the-board](../../.claude/test-cases/14-connect-agents-to-the-board.md)

**Rules:** [CLAUDE.md](../../CLAUDE.md), [PLAN.md](../PLAN.md), [DESIGN.md](../DESIGN.md)

## Done when

- [ ] The Central Folder has an Agent Guide that the app keeps current
- [ ] The guide explains the file format, the search for the correct Project, and the rules. Its examples load in the app without a problem
- [ ] The guide tells Agents not to delete Tasks and not to move them to a closed Status
- [ ] Settings shows each file, the exact text of the note, and a button to add or remove it
- [ ] The app changes no Agent file before the click
- [ ] The person can add an optional note to one Linked Repository and sees that the team can see it
- [ ] A note changes only the text between its own markers. Removal gives the original text
- [ ] Symbolic links and file permissions stay the same
- [ ] Tests and snapshots never change the real Agent files of the person

## Stages

Build the stages in order. In each stage the tester commits failing tests first, and the builder then makes them pass. Add the test case IDs to the names of the example tests.

### Stage 1: Guide and note text

**Files:**
- Create: `Sources/ChhokBoardKit/Agents/AgentGuide.swift`, `Sources/ChhokBoardKit/Agents/NoteBlock.swift`
- Test: `Tests/ChhokBoardKitTests/AgentTextTests.swift`

**Interfaces:**
- Consumes: `TaskFile`, `ProjectFile`
- Produces:

```swift
public enum AgentGuide {
    public static let exampleTask: String
    public static let exampleProject: String
    public static let text: String
    public static func globalNote(root: String) -> String
    public static func repositoryNote(root: String, project: BoardProject) -> String
}
public enum NoteBlock {
    public static func adding(_ note: String, to text: String) -> String
    public static func removing(from text: String) -> String
    public static func isPresent(in text: String) -> Bool
}
```

- **Write the failing tests**

```swift
@Test func theExamplesInTheGuideAreValid() throws {
    #expect(try TaskFile.decode(AgentGuide.exampleTask, id: "k7m2", defaultStatus: "To Do").tags == ["Files"])
    #expect(try ProjectFile.decode(AgentGuide.exampleProject, id: "chhok-board").statuses.count == 3)
    #expect(AgentGuide.text.contains(AgentGuide.exampleTask) && AgentGuide.text.contains(AgentGuide.exampleProject))
}

@Test func changesOnlyItsOwnBlock() {
    let own = "# My rules\n\nKeep this.\n"
    let first = NoteBlock.adding("One", to: own)
    #expect(first.hasPrefix(own) && NoteBlock.isPresent(in: first))
    let second = NoteBlock.adding("Two", to: first + "After\n")
    #expect(!second.contains("One") && second.contains("Two") && second.hasSuffix("After\n"))
    #expect(NoteBlock.removing(from: first) == own)
    #expect(NoteBlock.removing(from: own) == own)
}
```

- **Run `swift test --filter AgentTextTests`.** Expected: FAIL.
- **Implement `NoteBlock`** with the marker lines `<!-- chhok-board:start -->` and `<!-- chhok-board:end -->`. With only one marker in the text, `adding` puts a new block at the end, and `removing` changes nothing.
- **Write the guide text.** It contains these rules, in this order:
  1. This folder is the board. Each Project is a folder, and each Task is one Markdown file.
  2. To find the Project for a repository, compare its path with `repository` in each `project.md`.
  3. To make a Task, write a new file `<id>.md`. The ID is letter, digit, letter, digit, and no file has it yet. Only `title` is required.
  4. When you start a Task, set `status` to `In Progress`. Use only a Status from `project.md`.
  5. Never move a Task to a Status that is marked `closed`. Write the result in the Description, and the person closes the Task.
  6. Never delete a Task file or an Attachment.
  7. Read a file again directly before you change it. Change only the lines that you need, and keep unknown keys.
  8. Do not run git commands in this folder. The app keeps the history.
  9. The keys, their allowed values and the two examples.
- **Write the notes.** The global note is: `My task board is in <root>. When I ask about tasks, read <root>/AGENTS.md first. Find the project whose repository path matches the current folder.` The repository note names the folder of the Project directly.
- **Run the test again.** Expected: PASS.

### Stage 2: Install the guide and the notes

**Files:**
- Create: `Sources/ChhokBoardKit/Agents/NoteInstaller.swift`, `Sources/ChhokBoard/Views/SettingsView.swift`
- Modify: `Sources/ChhokBoardKit/Storage/BoardDisk.swift`, `Sources/ChhokBoard/Views/ProjectSettingsSheet.swift`, `Sources/ChhokBoard/ChhokBoardApp.swift`
- Test: `Tests/ChhokBoardKitTests/NoteInstallerTests.swift`

**Interfaces:**
- Consumes: `AgentGuide`, `NoteBlock`
- Produces: `public struct NoteInstaller: Sendable { public init(home: URL); public var globalFiles: [URL] { get }; public func repositoryFiles(in folder: URL) -> [URL]; public func install(_ note: String, in file: URL) throws; public func remove(from file: URL) throws; public func isInstalled(in file: URL) -> Bool }`, and on `BoardDisk`: `func writeGuide() throws`

- **Write the failing tests** in a temporary home folder.
  - `followsALink`: `.claude/CLAUDE.md` is a symbolic link to `dotfiles/CLAUDE.md`. After `install`, it is still a link, and the target has the block.
  - `keepsPermissions`: a file with the mode `0600` has the mode `0600` after `install`.
  - `choosesRepositoryFiles`: with `CLAUDE.md` only, the result is `CLAUDE.md`. With both files, the result is both. With no file, the result is `AGENTS.md`.
  - `guideIsCurrent`: `writeGuide` writes `AGENTS.md`, and it writes `CLAUDE.md` with the text `@AGENTS.md`. It replaces an old guide. A second call does not change the file date.
- **Run `swift test --filter NoteInstallerTests`.** Expected: FAIL. Implement. `globalFiles` is `.claude/CLAUDE.md` and `.codex/AGENTS.md`. `BoardModel.start` calls `writeGuide` after each successful load. Expected: PASS.
- **Build Settings** with the tabs `General` (light, dark or system) and `Agents`. The Agents tab shows each file path, its state, the exact note text, and the button `Add note` or `Remove note`. The app changes nothing before the click.
- **Add the same control for the Linked Repository** to the Project settings, with the text `Your team can see this change in git`.
- **Turn the buttons off when `AppPaths.isTest` is true.** Run `tools/snap.sh`. Expected: the snapshot `settings-agents` is correct, and `~/.claude/CLAUDE.md` did not change.
