# 03: Create projects and tasks

**What to build:** The person adds a Project and adds Tasks from the app. A correct Markdown file appears in the Central Folder for each one.

**Blocked by:** 01: Show task files as a board

**Status:** todo

**Test cases:** [03-create-projects-and-tasks](../../.claude/test-cases/03-create-projects-and-tasks.md)

**Rules:** [CLAUDE.md](../../CLAUDE.md), [PLAN.md](../PLAN.md), [DESIGN.md](../DESIGN.md)

## Done when

- [ ] The first start creates the Central Folder, and the empty window offers a new Project
- [ ] A new Project has a name, an icon, an optional Linked Repository, and the Statuses To Do, In Progress and Done
- [ ] Command-N and the add button of each column create a Task at the top of that column
- [ ] A title with only spaces creates nothing
- [ ] Titles with colons, quotes, `#` or Bangla text are the same after a restart
- [ ] Each Task gets a short ID that no other file in the Project uses
- [ ] Two Projects with the same name get different folders, and a name cannot create a folder outside the Central Folder

## Stages

Build the stages in order. In each stage the tester commits failing tests first, and the builder then makes them pass. Add the test case IDs to the names of the example tests.

### Stage 1: Create Tasks on disk

**Files:** change `Sources/ChhokBoardKit/Storage/BoardDisk.swift`. Test in `Tests/ChhokBoardKitTests/BoardDiskCreateTests.swift`.

**Interface produced, on `BoardDisk`:** `public func createTask(titled title: String, status: String, order: Double?, in project: String) throws -> BoardTask`

- The ID is new in the folder, also when a file with that name exists but does not load.
- Create the file with `.withoutOverwriting`. Try a new ID when it exists.

### Stage 2: Add Projects

**Files:** create `Sources/ChhokBoard/Views/NewProjectSheet.swift`. Change `RootView.swift` and `BoardModel.swift`.

**Interface produced, on `BoardModel`:** `func addProject(named: String, icon: String, repository: String?) async`

- After `addProject(named: "Recipe Notes", icon: "pot", repository: nil)`, `page` is `.project("recipe-notes")`.
- **Build `NewProjectSheet`** with the name, the icon and an optional folder from `NSOpenPanel`. Create is disabled for an empty name. Shift-Command-N opens it.
- The empty window shows the button `New project`.

### Stage 3: Quick add

**Files:** create `Sources/ChhokBoard/Views/QuickAddField.swift`. Change `BoardModel.swift` and `ChhokBoardApp.swift`.

**Interface produced, on `BoardModel`:** `public func addTask(titled title: String, status: String, in project: String) async`

- `addTask(titled: "  Call mom ", status: "To Do", in: "home")` puts a Task with the title `Call mom` before `t1`, and `openTask` is its key. A title with only spaces adds nothing. Use `BoardOrder.place` for the order.
- **Build quick add.** The add button of a column shows a field at the top of that column. Command-N shows it in the first column. On All Projects, Command-N opens the first Project first. Return adds the Task, and Escape closes the field.
