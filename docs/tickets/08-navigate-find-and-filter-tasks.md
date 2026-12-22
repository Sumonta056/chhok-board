# 08: Navigate, find and filter tasks

**What to build:** The person changes between Projects, sees all open Tasks in one view, and finds a Task by text, Priority or Tag.

**Blocked by:** 01: Show task files as a board

**Status:** review

**Test cases:** [08-navigate-find-and-filter-tasks](../../.claude/test-cases/08-navigate-find-and-filter-tasks.md)

**Rules:** [CLAUDE.md](../../CLAUDE.md), [PLAN.md](../PLAN.md), [DESIGN.md](../DESIGN.md)

## Done when

- [ ] The button in the sidebar expands and collapses it, and the app remembers the state
- [ ] Collapsed icons show the Project name as a tooltip and for VoiceOver
- [ ] All Projects shows only open Tasks, in one section for each Project, with the most urgent first
- [ ] Search looks in the title, the Description and the Tags, and ignores case and accents
- [ ] The text, Priority and Tag filters work together, and an empty result has a message
- [ ] The person can change between light and dark mode, and the app remembers the choice
- [ ] The Project title and all controls stay readable in a narrow window

## Stages

Build the stages in order. In each stage the tester commits failing tests first, and the builder then makes them pass. Add the test case IDs to the names of the example tests.

### Stage 1: Filter and sections

**Files:** create `Sources/ChhokBoardKit/Model/BoardFilter.swift` and `BoardModel+Sections.swift`. Test in `Tests/ChhokBoardKitTests/BoardFilterTests.swift`.

**Interfaces produced:**

```swift
public struct BoardFilter: Equatable, Sendable {
    public var search: String, priority: Priority?, tag: String?
    public func matches(_ task: BoardTask) -> Bool
}
public struct ProjectSection: Identifiable, Sendable { public let project: BoardProject; public let tasks: [BoardTask]; public var id: String { project.id } }
```

On `BoardModel`: `public var filter: BoardFilter`, `func sections() -> [ProjectSection]`, `var allTags: [String]`. `columns(of:)` now uses the filter.

- `BoardFilter(search: "CAFE")` matches the title `Café list`. Search looks in the title, the Description and the Tags.
- `sectionsSortByUrgency`: closed Tasks are absent, `urgent` is first, and an earlier Due Date is first when the Priority is equal.

### Stage 2: Expanded sidebar

**Files:** change `Sidebar.swift`.

- **Build the sidebar.** It is 72 points wide when collapsed, which is the default, and 248 points when expanded. The state is in `UserDefaults`. The real window buttons are at the top, and the sidebar button is below them. When expanded, the button is at the right of the window buttons. Command-Control-S does the same. Collapsed icons have a tooltip and an accessibility label with the Project name.

### Stage 3: Toolbar and All Projects

**Files:** create `Sources/ChhokBoard/Views/BoardToolbar.swift` and `AllProjectsView.swift`.

- **Build the toolbar** as in `.bar` of the prototype: icon, title, linked folder, search, priority filter, Tag filter, light or dark button, and New task. Below 800 points, New task shows only its icon. Below 600 points, the title has its own row. Command-F puts the focus in the search field.
- **Build All Projects** as in `.all` and `.row` of the prototype. Without a match, show `No open tasks match`.
- **Run `./build.sh` and `tools/snap.sh`.** Expected: the snapshots `all`, `quick-add`, `filter` and `narrow` look like the prototype.
