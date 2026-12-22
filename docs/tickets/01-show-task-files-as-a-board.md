# 01: Show task files as a board

**What to build:** The person opens the app and sees the Projects and Tasks of the Central Folder as a Board. Each Status is a colored column, and each Task is a card. This ticket only reads files.

**Blocked by:** None (can start immediately)

**Status:** done

**Test cases:** [01-show-task-files-as-a-board](../../.claude/test-cases/01-show-task-files-as-a-board.md)

**Rules:** [CLAUDE.md](../../CLAUDE.md), [PLAN.md](../PLAN.md), [DESIGN.md](../DESIGN.md)

## Done when

- [x] The build command installs an app that opens with the approved default layout: narrow sidebar and light mode
- [x] A Project folder with example files shows the correct columns, order, Status colors and cards
- [x] A card shows Priority, Tags, Due Date, checklist count, Attachment count and the first image, when they exist
- [x] A late open Task shows as late, and a closed Task does not
- [x] Files with Windows line ends, Bangla text, unknown header keys, and a `---` line in the Description load correctly
- [x] One broken Task file does not stop the other Tasks from loading
- [x] Without a Project, or when the folder cannot be read, the window explains the state
- [x] The app changes no Task file or Project file
- [x] Snapshots of the Board in light and dark mode match the prototype

## Stages

Build the stages in order. In each stage the tester commits failing tests first, and the builder then makes them pass. Add the test case IDs to the names of the example tests.

### Stage 1: Package and front matter

**Files:**
- Create: `Package.swift`, `.gitignore`, `Sources/ChhokBoardKit/Format/FrontMatter.swift`
- Test: `Tests/ChhokBoardKitTests/FrontMatterTests.swift`

**Interfaces:**
- Consumes: nothing
- Produces:

```swift
public struct FrontMatter: Equatable, Sendable {
    public enum Value: Equatable, Sendable { case scalar(String), list([String]), block([String]) }
    public var body: String
    public init()
    public init(text: String) throws(FormatError)
    public subscript(key: String) -> Value? { get }
    public mutating func set(_ key: String, to value: Value?)
    public var text: String { get }
}
public enum FormatError: Error, Equatable, Sendable {
    case missingHeader, unclosedHeader, badLine(Int), badValue(key: String, value: String), missingKey(String)
}
```

- **Create the package.** Library target `ChhokBoardKit` and test target `ChhokBoardKitTests`, platform `.macOS(.v26)`. `.gitignore` contains `.build/`, `.DS_Store` and `*.icns`.

- **Write the failing tests**

```swift
@Test func changesOnlyTheKeyThatIsSet() throws {
    let text = "---\n# made by hand\ntitle: Old\nextra:\n  deep: |\n    a\n    b\n---\n\nBody\n---\nmore\n"
    var matter = try FrontMatter(text: text)
    #expect(matter.text == text)
    #expect(matter.body == "Body\n---\nmore\n")
    matter.set("title", to: .scalar("New"))
    #expect(matter.text == text.replacingOccurrences(of: "Old", with: "New"))
}

@Test(arguments: ["Fix: the bug", "a #tag", "\"quoted\"", "back\\slash", "ছক বোর্ড", " space ", "- dash", "[x]", "true", ""])
func scalarSurvives(_ value: String) throws {
    var matter = FrontMatter()
    matter.set("title", to: .scalar(value))
    matter.set("tags", to: .list([value, "b, c"]))
    matter.set("checklist", to: .block([value]))
    let again = try FrontMatter(text: matter.text)
    #expect(again["title"] == .scalar(value))
    #expect(again["tags"] == .list([value, "b, c"]))
    #expect(again["checklist"] == .list([value]))
}

@Test func keepsWindowsLineEnds() throws {
    let text = "---\r\ntitle: A\r\n---\r\n\r\nOne\r\nTwo\r\n"
    var matter = try FrontMatter(text: text)
    #expect(matter["title"] == .scalar("A"))
    #expect(matter.body == "One\nTwo\n")
    matter.set("title", to: .scalar("B"))
    #expect(matter.text == text.replacingOccurrences(of: ": A", with: ": B"))
}

@Test func readsBothListStyles() throws {
    let matter = try FrontMatter(text: "---\na: [x, 'y z']\nb:\n- x\n- \"y z\"\nc: []\n---\n")
    #expect(matter["a"] == .list(["x", "y z"]))
    #expect(matter["b"] == .list(["x", "y z"]))
    #expect(matter["c"] == .list([]))
}

@Test func reportsBrokenHeaders() {
    #expect(throws: FormatError.missingHeader) { try FrontMatter(text: "Hello") }
    #expect(throws: FormatError.unclosedHeader) { try FrontMatter(text: "---\ntitle: A\n") }
    #expect(throws: FormatError.badLine(2)) { try FrontMatter(text: "---\nno colon here\n---\n") }
}
```

- **Run `swift test --filter FrontMatterTests`.** Expected: FAIL, `cannot find 'FrontMatter' in scope`.

- **Implement `FrontMatter`.** Decide these points as follows:
  - Split the text into lines on the unicode scalar `\n` and remove a last `\r`. In Swift, `"\r\n"` is one `Character`, so a split on `Character` fails.
  - Ignore a byte order mark at the start. Write `\r\n` again when the first line had it.
  - Keep each entry as `(key, rawLines)`. A line that starts with a space, `- ` or `#`, or an empty line, belongs to the entry before it. Lines before the first key are an entry without a key.
  - One empty line between the header and the body belongs to the header. Keep whether it was there. A new `FrontMatter` writes it when the body is not empty.
  - Write a scalar without quotes only when that is safe. Use double quotes with `\"`, `\\` and `\n` when the value is empty, has a space at an end, starts with one of ``-?:,[]{}#&*!|>'"%@` ``, contains `: `, ` #` or a line break, ends with `:`, or is `true`, `false`, `yes`, `no`, `null` or `~`. In lists, also quote a value that contains `,`, `[` or `]`.
  - `subscript` returns `.scalar` or `.list`, never `.block`. For a value that starts with `|`, `>`, `{` or `&`, it returns the raw text as `.scalar`.
  - `set` with `nil` removes the entry. A new key goes at the end of the header.

- **Run `swift test --filter FrontMatterTests`.** Expected: PASS.

### Stage 2: Task values

**Files:**
- Create: `Sources/ChhokBoardKit/Format/BoardTask.swift`, `Sources/ChhokBoardKit/Format/Due.swift`
- Test: `Tests/ChhokBoardKitTests/DueTests.swift`

**Interfaces:**
- Consumes: nothing
- Produces:

```swift
public enum Priority: String, CaseIterable, Comparable, Sendable { case urgent, high, normal, low, none }
public struct ChecklistItem: Equatable, Sendable { public var text: String; public var done: Bool }
public struct Day: Equatable, Comparable, Hashable, Sendable {
    public let year: Int, month: Int, day: Int
    public init?(_ text: String)
    public init(_ date: Date, calendar: Calendar)
    public var text: String { get }
}
public struct ClockTime: Equatable, Sendable {
    public let hour: Int, minute: Int
    public init?(_ text: String)
    public var text: String { get }
    public static let morning: ClockTime
}
public struct Due: Equatable, Sendable { public var day: Day; public var remind: ClockTime }
public struct BoardTask: Equatable, Identifiable, Sendable {
    public let id: String
    public var title: String, status: String, priority: Priority, tags: [String]
    public var due: Due?, order: Double?, checklist: [ChecklistItem], description: String
    public init(id: String, title: String, status: String)
    public func isLate(today: Day, closed: Bool) -> Bool
    public static func newID(avoiding used: Set<String>) -> String
}
```

- **Write the failing tests**

```swift
@Test func daysAreStrict() {
    #expect(Day("2026-12-25")?.text == "2026-12-25")
    #expect(Day("2026-02-30") == nil)
    #expect(Day("25/12/2026") == nil)
    #expect(ClockTime("9:05")?.text == "09:05")
    #expect(ClockTime("24:00") == nil)
    #expect(ClockTime.morning.text == "09:00")
}

@Test func lateMeansAnEarlierDayAndOpen() {
    var task = BoardTask(id: "a", title: "A", status: "To Do")
    task.due = Due(day: Day("2026-12-21")!, remind: .morning)
    #expect(task.isLate(today: Day("2026-12-22")!, closed: false))
    #expect(!task.isLate(today: Day("2026-12-21")!, closed: false))
    #expect(!task.isLate(today: Day("2026-12-22")!, closed: true))
}

@Test func newIDsAreShortAndUnique() {
    var used: Set<String> = []
    for _ in 0..<2000 { used.insert(BoardTask.newID(avoiding: used)) }
    #expect(used.count == 2000)
    #expect(used.allSatisfy { $0.wholeMatch(of: /[a-z][0-9][a-z][0-9]/) != nil })
}
```

- **Run `swift test --filter DueTests`.** Expected: FAIL, types not found.
- **Implement both files.** `urgent` sorts first. An ID is letter, digit, letter, digit. After 50 collisions, add one more letter and digit pair.
- **Run `swift test --filter DueTests`.** Expected: PASS.

### Stage 3: Task files

**Files:**
- Create: `Sources/ChhokBoardKit/Format/TaskFile.swift`
- Test: `Tests/ChhokBoardKitTests/TaskFileTests.swift`

**Interfaces:**
- Consumes: `FrontMatter`, `FormatError`, `BoardTask`
- Produces:

```swift
public enum TaskFile {
    public static func decode(_ text: String, id: String, defaultStatus: String) throws(FormatError) -> BoardTask
    public static func encode(_ task: BoardTask, over text: String?) throws(FormatError) -> String
}
```

- **Write the failing tests.** Put the `k7m2.md` example from `docs/PLAN.md` in the constant `example`.

```swift
@Test func readsTheExample() throws {
    let task = try TaskFile.decode(example, id: "k7m2", defaultStatus: "To Do")
    #expect(task.title == "Restore a task from the Trash")
    #expect(task.priority == .high)
    #expect(task.tags == ["Files"])
    #expect(task.due == Due(day: Day("2026-12-25")!, remind: ClockTime("09:00")!))
    #expect(task.order == 1000)
    #expect(task.checklist == [.init(text: "Find the original folder", done: false), .init(text: "Handle a folder that no longer exists", done: true)])
    #expect(task.description.hasPrefix("Put the file back"))
    #expect(try TaskFile.encode(task, over: example) == example)
}

@Test func fillsDefaults() throws {
    let task = try TaskFile.decode("---\ntitle: Small\npriority: High\n---\n", id: "a1b2", defaultStatus: "Ideas")
    #expect(task.id == "a1b2" && task.status == "Ideas" && task.priority == .high)
    #expect(task.due == nil && task.order == nil && task.description == "")
}

@Test func namesTheBadKey() {
    #expect(throws: FormatError.badValue(key: "due", value: "tomorrow")) {
        try TaskFile.decode("---\ntitle: A\ndue: tomorrow\n---\n", id: "a", defaultStatus: "To Do")
    }
    #expect(throws: FormatError.missingKey("title")) {
        try TaskFile.decode("---\nstatus: To Do\n---\n", id: "a", defaultStatus: "To Do")
    }
}

@Test func changesOneLineForOneField() throws {
    let source = example.replacingOccurrences(of: "order: 1000", with: "order: 1000\nowner: me")
    var task = try TaskFile.decode(source, id: "k7m2", defaultStatus: "To Do")
    task.status = "In Progress"
    #expect(try TaskFile.encode(task, over: source) == source.replacingOccurrences(of: "status: To Do", with: "status: In Progress"))
}
```

- **Run `swift test --filter TaskFileTests`.** Expected: FAIL.
- **Implement `TaskFile`.**
  - `encode` decodes the old text, compares each field, and calls `set` only for fields that changed. Without old text, it writes the keys in the order of the example in `docs/PLAN.md` and leaves out empty values.
  - Always correct a wrong header `id`.
  - A checklist entry without `[ ]` or `[x]` is an item that is not done.
  - Write `order` without a decimal point when it is a whole number.
- **Run `swift test --filter TaskFileTests`.** Expected: PASS.

### Stage 4: Project files

**Files:**
- Create: `Sources/ChhokBoardKit/Format/BoardProject.swift`, `Sources/ChhokBoardKit/Format/ProjectFile.swift`
- Test: `Tests/ChhokBoardKitTests/ProjectFileTests.swift`

**Interfaces:**
- Consumes: `FrontMatter`, `FormatError`
- Produces:

```swift
public enum StatusColor: String, CaseIterable, Sendable { case blue, amber, green, purple, teal, pink }
public struct BoardStatus: Equatable, Identifiable, Sendable { public var name: String, color: StatusColor, closed: Bool; public var id: String { name } }
public enum StatusError: Error, Equatable, Sendable { case emptyName, duplicateName, badCharacter, lastOpen, lastClosed }
public struct BoardProject: Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String, icon: String, repository: String?
    public private(set) var statuses: [BoardStatus]
    public init(id: String, name: String)
    public func status(named name: String) -> BoardStatus?
    public mutating func addStatus(_ name: String) throws(StatusError)
    public mutating func renameStatus(_ old: String, to new: String) throws(StatusError)
    public mutating func removeStatus(_ name: String) throws(StatusError)
    public mutating func moveStatus(from: Int, to: Int)
    public mutating func setClosed(_ closed: Bool, for name: String) throws(StatusError)
    public mutating func setColor(_ color: StatusColor, for name: String)
    public static func folderName(for name: String, avoiding used: Set<String>) -> String
}
public enum ProjectFile {
    public static func decode(_ text: String, id: String) throws(FormatError) -> BoardProject
    public static func encode(_ project: BoardProject, over text: String?) throws(FormatError) -> String
}
```

- **Write the failing tests.** Put the `project.md` example from `docs/PLAN.md` in the constant `example`.

```swift
@Test func readsAndWritesTheExample() throws {
    let project = try ProjectFile.decode(example, id: "chhok-board")
    #expect(project.statuses.map(\.name) == ["To Do", "In Progress", "Done"])
    #expect(project.statuses.map(\.color) == [.blue, .amber, .green])
    #expect(project.statuses.map(\.closed) == [false, false, true])
    #expect(try ProjectFile.encode(project, over: example) == example)
}

@Test func protectsTheStatusList() throws {
    var project = BoardProject(id: "a", name: "A")
    #expect(throws: StatusError.duplicateName) { try project.addStatus("to do") }
    #expect(throws: StatusError.badCharacter) { try project.addStatus("A | B") }
    #expect(throws: StatusError.lastClosed) { try project.removeStatus("Done") }
    try project.addStatus("In Review")
    #expect(project.statuses.map(\.name) == ["To Do", "In Progress", "In Review", "Done"])
    #expect(project.statuses[2].color == .purple)
}

@Test func makesFolderNames() {
    #expect(BoardProject.folderName(for: "Home Server!", avoiding: []) == "home-server")
    #expect(BoardProject.folderName(for: "Home Server", avoiding: ["home-server"]) == "home-server-2")
    #expect(BoardProject.folderName(for: "ছক বোর্ড", avoiding: []) == "ছক-বোর্ড")
    #expect(BoardProject.folderName(for: "../..", avoiding: []) == "project")
}
```

- **Run `swift test --filter ProjectFileTests`.** Expected: FAIL.
- **Implement both files.** A new Status goes before the first closed Status and gets the first unused color. Folder names keep letters, marks and digits of any language and change every other run of characters to `-`. The default icon is `board`. A missing `statuses` key gives the three default Statuses.
- **Run `swift test`.** Expected: PASS, all suites.

### Stage 5: Load the Central Folder

**Files:**
- Create: `Sources/ChhokBoardKit/Storage/BoardDisk.swift`, `Sources/ChhokBoardKit/Storage/BoardSnapshot.swift`
- Test: `Tests/ChhokBoardKitTests/BoardDiskLoadTests.swift`, `Tests/ChhokBoardKitTests/TemporaryBoard.swift`

**Interfaces:**
- Consumes: `TaskFile`, `ProjectFile`
- Produces:

```swift
public struct TaskKey: Hashable, Sendable { public let project: String, id: String }
public struct Attachment: Equatable, Identifiable, Sendable { public let name: String, url: URL; public var link: String { get }; public var id: String { name } }
public struct FileProblem: Equatable, Identifiable, Sendable { public let path: String, message: String; public var id: String { path } }
public struct BoardSnapshot: Equatable, Sendable {
    public var projects: [BoardProject]
    public var tasks: [TaskKey: BoardTask]
    public var attachments: [TaskKey: [Attachment]]
    public var problems: [FileProblem]
}
public actor BoardDisk {
    public let root: URL
    public init(root: URL)
    public func load() throws -> BoardSnapshot
    public func createProject(named name: String, icon: String, repository: String?) throws -> BoardProject
}
```

- **Write `TemporaryBoard`,** a test helper that makes a unique folder in `FileManager.default.temporaryDirectory`, has `write(_ path: String, _ text: String)` and `read(_ path: String) -> String`, and deletes the folder in `deinit`.
- **Write the failing tests**

```swift
@Test func oneBrokenFileDoesNotHideTheBoard() async throws {
    let board = TemporaryBoard()
    board.write("home/project.md", "---\nname: Home\n---\n")
    board.write("home/a1b2.md", "---\ntitle: Good\n---\n")
    board.write("home/c3d4.md", "---\ntitle: Bad\ndue: tomorrow\n---\n")
    board.write("home/attachments/a1b2/x.png", "x")
    board.write("home/.hidden.md", "x")
    let snapshot = try await BoardDisk(root: board.root).load()
    #expect(snapshot.projects.map(\.name) == ["Home"])
    #expect(snapshot.tasks.count == 1)
    #expect(snapshot.problems == [FileProblem(path: "home/c3d4.md", message: "The value of due is not correct: tomorrow")])
    #expect(snapshot.attachments[TaskKey(project: "home", id: "a1b2")]?.first?.link == "attachments/a1b2/x.png")
}

@Test func createsTheFolderAndAProject() async throws {
    let board = TemporaryBoard()
    let disk = BoardDisk(root: board.root.appending(path: "new"))
    #expect(try await disk.load().projects.isEmpty)
    let project = try await disk.createProject(named: "Home Server", icon: "server", repository: nil)
    #expect(project.id == "home-server")
    #expect(try await disk.load().projects == [project])
}
```

- **Run `swift test --filter BoardDiskLoadTests`.** Expected: FAIL.
- **Implement.** A Project is a direct subfolder that contains `project.md`. Read `.md` files in it, except `project.md`, `AGENTS.md`, `CLAUDE.md` and hidden files. Do not follow symbolic links. Sort Projects by name. A Task without a Status gets the first Status. Write all files with `Data.write(options: .atomic)`.
- **Run the test again.** Expected: PASS.

### Stage 6: Order in a column

**Files:**
- Create: `Sources/ChhokBoardKit/Storage/BoardOrder.swift`
- Test: `Tests/ChhokBoardKitTests/BoardOrderTests.swift`

**Interfaces:**
- Consumes: `BoardTask`
- Produces:

```swift
public enum BoardOrder {
    public static func sorted(_ tasks: [BoardTask]) -> [BoardTask]
    public static func place(_ id: String, before next: String?, in column: [BoardTask]) -> [String: Double]
    public static func slot(at y: Double, frames: [(id: String, minY: Double, maxY: Double)], dragging: String) -> String?
}
```

`place` returns only the orders that must change. `slot` returns the ID of the Task that must follow the dropped Task, or `nil` for the end.

- **Write the failing tests**

```swift
func column(_ orders: [Double?]) -> [BoardTask] {
    orders.enumerated().map { index, order in
        var task = BoardTask(id: "t\(index)", title: "", status: "To Do")
        task.order = order
        return task
    }
}

@Test func usesTheMiddle() {
    #expect(BoardOrder.place("new", before: "t1", in: column([1000, 2000])) == ["new": 1500])
    #expect(BoardOrder.place("new", before: "t0", in: column([1000])) == ["new": 0])
    #expect(BoardOrder.place("new", before: nil, in: column([1000])) == ["new": 2000])
    #expect(BoardOrder.place("new", before: nil, in: []) == ["new": 1000])
}

@Test func numbersAgainWhenThereIsNoSpaceOrNoOrder() {
    #expect(BoardOrder.place("new", before: "t1", in: column([1, 1.0000001])) == ["t0": 1000, "new": 2000, "t1": 3000])
    #expect(BoardOrder.place("new", before: "t1", in: column([1000, nil])) == ["new": 2000, "t1": 3000])
}

@Test func tasksWithoutOrderComeLast() {
    #expect(BoardOrder.sorted(column([nil, 5, 1])).map(\.id) == ["t2", "t1", "t0"])
}

@Test func findsTheSlot() {
    let frames = [(id: "a", minY: 0.0, maxY: 100.0), (id: "b", minY: 108.0, maxY: 208.0)]
    #expect(BoardOrder.slot(at: 20, frames: frames, dragging: "x") == "a")
    #expect(BoardOrder.slot(at: 60, frames: frames, dragging: "x") == "b")
    #expect(BoardOrder.slot(at: 300, frames: frames, dragging: "x") == nil)
    #expect(BoardOrder.slot(at: 20, frames: frames, dragging: "a") == "b")
}
```

- **Run `swift test --filter BoardOrderTests`.** Expected: FAIL.
- **Implement.** Number the full column again in steps of 1000 when a neighbor has no order or when the gap is smaller than 0.001. Tasks with equal order sort by ID.
- **Run the test again.** Expected: PASS.

### Stage 7: App bundle, window and snapshots

**Files:**
- Modify: `Package.swift`
- Create: `Info.plist`, `build.sh`, `tools/make-icon.sh`, `tools/snap.sh`, `Sources/ChhokBoard/ChhokBoardApp.swift`, `Sources/ChhokBoard/AppPaths.swift`, `Sources/ChhokBoard/Snapshot.swift`, `Sources/ChhokBoard/Design/Design.swift`, `Tests/Fixtures/board/`

**Interfaces:**
- Consumes: nothing
- Produces:

```swift
enum AppPaths { static var root: URL { get }; static var isTest: Bool { get }; static var today: Day { get } }
enum Space { static let xs = 4.0, sm = 8.0, md = 12.0, lg = 16.0, xl = 20.0, xxl = 24.0 }
extension Color { static let side, page, card, raised, field, hairline, ink, second, muted, accent, accentInk, late: Color }
extension Font { static func ui(_ size: Double, _ weight: Font.Weight = .medium) -> Font; static func code(_ size: Double) -> Font }
extension StatusColor { var color: Color { get }; var ink: Color { get }; var wash: Color { get } }
```

- **Add the executable target `ChhokBoard`** with the dependency `ChhokBoardKit` and `.defaultIsolation(MainActor.self)`.
- **Create `Info.plist`.** Bundle ID `local.chhokboard.app`, name `Chhok Board`, executable `ChhokBoard`, icon `AppIcon`, minimum system 26.0.
- **Create `tools/make-icon.sh`.** It makes `AppIcon.icns` from `logo.png` with `sips` and `iconutil`, on a white rounded square with a margin of 10 percent. `logo.png` is 512 pixels, so 512 is the largest size.
- **Work without `logo.png`.** Git ignores this file because its licence is not known. When it is absent, the build uses the default macOS icon, and the sidebar shows the SF Symbol `rectangle.split.3x1`. The build and the tests must pass in both cases.
- **Create `build.sh`.** It runs `swift build -c release` and makes `.build/Chhok Board.app` in the current worktree, so parallel worktrees do not change the app of each other. It signs with `codesign --force --sign -`. Only `--install` copies the app to `~/Applications`, closes the old copy and opens the new one. It stops at the first error.
- **Create `AppPaths`.** `root` is the environment value `APP_ROOT`, or `~/ChhokBoard`. `today` is `APP_TODAY`, or the current day. `isTest` is true when `APP_ROOT` is set. Then `UserDefaults` uses a separate suite, so a test does not change the settings of the person.
- **Create the design values.** Copy the light and dark hex values from `:root` and `:root[data-theme="dark"]` in the prototype. Copy the six Status colors from `tones` in the prototype, in the order blue, amber, green, purple, teal, pink. `ink` is 62 percent Status color mixed with text, and `wash` is 9 percent mixed with the page. Use `NSColor(name:dynamicProvider:)` for light and dark values.
- **Create the window.** One `Window` with `.windowStyle(.hiddenTitleBar)`, a default size of 1472 by 916 and a minimum size of 900 by 560. The setting `appearance` is `light`, `dark` or `system`, with the default `light`, in `UserDefaults`.
- **Create the fixture and snapshot mode.** The fixture has the three example Projects of the prototype as files. `tools/snap.sh` copies it to a new temporary folder and starts the app of the current worktree with `APP_ROOT`, `APP_TODAY=2026-12-22` and `APP_SNAPSHOT=<folder>`. The app writes `<name>-light.png` and `<name>-dark.png` and closes. Snapshot mode does nothing without `APP_ROOT`.
- **Run `./build.sh --install`, then `tools/snap.sh`.** Expected: an empty window with the page color opens, and two PNG files exist. Look at both.

### Stage 8: Board model, read only

**Files:** create `Sources/ChhokBoardKit/Model/BoardModel.swift` and `Tests/ChhokBoardKitTests/BoardModelTests.swift`.

**Interfaces produced:**

```swift
public enum Page: Hashable, Sendable { case all, project(String) }
public struct Column: Identifiable, Sendable { public let status: BoardStatus; public let tasks: [BoardTask]; public var id: String { status.id } }
@MainActor @Observable public final class BoardModel {
    public init(disk: BoardDisk, history: GitHistory? = nil, saveDelay: Duration = .milliseconds(500))
    public private(set) var projects: [BoardProject], tasks: [TaskKey: BoardTask], attachments: [TaskKey: [Attachment]]
    public private(set) var problems: [FileProblem], loadError: String?
    public var page: Page, openTask: TaskKey?
    public func start() async
    public func reload() async
    public func columns(of project: String) -> [Column]
    public func openCount(of project: String?) -> Int
    public func hasUnknownStatus(_ key: TaskKey) -> Bool
}
```

- Leave `history` out of `init` in this ticket. Ticket 10 adds it with the default `nil`. Ticket 04 adds `saveDelay`.
- `columns` puts a Task with an unknown Status in the first column.
- Test helper `makeModel(_ board: TemporaryBoard) async throws -> BoardModel`: a started model with the Project `home` and the Tasks `t1`, `t2` and `t3` in `To Do`, with the orders 1000, 2000 and 3000.
- `start` selects the first Project, or `.all` when there is none.

### Stage 9: Collapsed sidebar and start states

**Files:** create `Sources/ChhokBoard/Views/RootView.swift`, `Sidebar.swift` and `ProjectIcon.swift` in the same folder.

**Interfaces produced:** `struct ProjectIcon: View { init(_ name: String) }` and `enum ProjectIcons { static let names: [String] }`.

- Build the collapsed sidebar, 72 points wide: window buttons, logo, All Projects, then the Projects. Tooltips and accessibility labels have the Project name. Ticket 08 adds the button that expands it.
- **Map the 12 icon names** of the prototype to SF Symbols: `board` to `rectangle.split.3x1`, `pot` to `frying.pan`, `server` to `server.rack`, `code` to `chevron.left.forwardslash.chevron.right`, `book` to `book`, `globe` to `globe`, `phone` to `iphone`, `cart` to `cart`, `leaf` to `leaf`, `home` to `house`, `flask` to `flask`, `music` to `music.note`. Another name shows `rectangle.split.3x1`.
- **Build the start states.** Without a Project: `ContentUnavailableView` with the title `No projects`. With `loadError`: the reason and the button `Try again`.

### Stage 10: Columns and cards

**Files:**
- Create: `Sources/ChhokBoard/Views/BoardView.swift`, `Sources/ChhokBoard/Views/ColumnView.swift`, `Sources/ChhokBoard/Views/CardView.swift`, `Sources/ChhokBoard/Views/StatusGlyph.swift`, `Sources/ChhokBoardKit/Model/DueText.swift`
- Test: `Tests/ChhokBoardKitTests/DueTextTests.swift`

**Interfaces:**
- Consumes: `BoardModel.columns(of:)`, design values
- Produces: `public enum DueText { public static func text(for day: Day, today: Day, late: Bool, locale: Locale) -> String }`, `struct CardView: View { init(key: TaskKey, task: BoardTask, selected: Bool) }`, `struct StatusGlyph: View { init(_ status: BoardStatus, in project: BoardProject) }`

- **Write the failing test.** For the locale `en_GB` and today `2026-12-22`: the same day gives `Today`, `2026-12-23` gives `Tomorrow`, `2026-12-25` gives `25 Dec`, `2027-01-03` gives `3 Jan 2027`, and `2026-12-21` with `late: true` gives `Late, 21 Dec`.
- **Run `swift test --filter DueTextTests`.** Expected: FAIL. Implement `DueText`. Expected: PASS.
- **Build the views** from `.col`, `.card`, `.meta`, `.tag` and `.stick` in the prototype.
  - A column is 248 to 336 points wide. The board scrolls sideways, and each column scrolls down with a `LazyVStack`.
  - The first Attachment that is an image shows at the top of the card, 128 points high. Load a small version with `CGImageSourceCreateThumbnailAtIndex` away from the main actor, and keep it in an `NSCache` with the file date in the key.
  - The selected card has the accent border and the pointer stick.
  - A Task with an unknown Status shows `Unknown status: <name>`. A Task with a conflict shows `Two versions of the description`, or `Two versions` for another field.
  - Tag colors come from a stable hash of the Tag name. Do not use `hashValue`, because it changes at each start.
- **Run `./build.sh` and `tools/snap.sh`.** Expected: the snapshot `board` looks like the prototype, in light and dark mode.
