@testable import ChhokBoardKit
import Foundation
import Testing

private final class SlowID: Sendable {
    let isAsked: AsyncStream<Void>
    private let asked: AsyncStream<Void>.Continuation
    private let gate = DispatchSemaphore(value: 0)

    init() {
        (isAsked, asked) = AsyncStream.makeStream()
    }

    func make(_ used: Set<String>) -> String {
        asked.yield()
        if gate.wait(timeout: .now() + 20) == .timedOut { Issue.record("The test did not release the disk in time") }
        return BoardTask.newID(avoiding: used)
    }

    func waitUntilAsked() async {
        for await _ in isAsked { return }
    }

    func release() {
        gate.signal()
    }
}

enum AddWay: CaseIterable, Sendable {
    case addTask, submitQuickAdd
}

@MainActor
private final class SaveStep {
    var action: () -> Void = {}
    private(set) var runs = 0

    nonisolated func makeID(_ used: Set<String>) -> String {
        DispatchQueue.main.sync {
            MainActor.assumeIsolated {
                runs += 1
                action()
            }
        }
        return BoardTask.newID(avoiding: used)
    }
}

@MainActor
@Suite(.mainActorLimit) struct BoardModelQuickAddTests {
    private let board = TemporaryBoard()

    private func makeTwoProjects() async throws -> BoardModel {
        board.write("work/project.md", "---\nname: Work\nstatuses:\n  - Ideas\n  - Ready\n---\n")
        let model = try await makeModel(board)
        try #require(model.projects.map(\.id) == ["home", "work"])
        return model
    }

    private func titles(_ model: BoardModel, in project: String = "home") -> [[String]] {
        model.columns(of: project).map { $0.tasks.map(\.title) }
    }

    private func isReadable(_ message: String) -> Bool {
        let codeTexts = ["ChhokBoardKit", "DiskError", "Domain=", "unknownProject", "be completed"]
        return !message.isEmpty && !codeTexts.contains { message.contains($0) }
    }

    private func expectDraftAfterAnError(_ model: BoardModel, title: String, oldFocus: UUID) throws -> UUID {
        let draft = try #require(model.quickAdd)
        #expect(draft.title == title)
        #expect(draft.project == "home")
        #expect(draft.status == "In Progress")
        #expect(isReadable(try #require(draft.error)))
        #expect(!draft.isSaving)
        #expect(draft.focusRequest != oldFocus)
        #expect(model.actionError == nil)
        #expect(titles(model) == [["Task t1", "Task t2", "Task t3"], [], []])
        #expect(model.openTask == nil)
        return draft.focusRequest
    }

    @Test("T03-10 The typed title stays after an error, and the next try saves it", arguments: [
        0o500, 0o000, nil,
    ] as [Int?])
    func titleStaysAfterAnError(_ permissions: Int?) async throws {
        let model = try await makeModel(board)
        let title = "  Call: mom #1 "
        model.startQuickAdd(to: "In Progress", in: "home")
        model.quickAdd?.title = title
        let first = try #require(model.quickAdd?.focusRequest)

        if let permissions {
            board.setPermissions(permissions, of: "home")
        } else {
            try FileManager.default.removeItem(at: board.root.appending(path: "home"))
        }
        defer { if permissions != nil { board.setPermissions(0o755, of: "home") } }

        await model.submitQuickAdd()
        let second = try expectDraftAfterAnError(model, title: title, oldFocus: first)
        await model.submitQuickAdd()
        _ = try expectDraftAfterAnError(model, title: title, oldFocus: second)

        if permissions != nil {
            board.setPermissions(0o755, of: "home")
        } else {
            board.write("home/project.md", "---\nname: Home\n---\n")
            for (id, order) in [("t1", 1000), ("t2", 2000), ("t3", 3000)] {
                board.write("home/\(id).md", "---\ntitle: Task \(id)\nstatus: To Do\norder: \(order)\n---\n")
            }
        }
        await model.submitQuickAdd()
        #expect(model.quickAdd == nil)
        #expect(model.actionError == nil)
        #expect(titles(model) == [["Task t1", "Task t2", "Task t3"], ["Call: mom #1"], []])
        let id = try #require(model.openTask?.id)
        #expect(board.read("home/\(id).md").contains("Call: mom #1"))
    }

    @Test("T03-16 Quick add on a Board opens the first Status of that Project")
    func startOnABoard() async throws {
        let model = try await makeTwoProjects()
        model.page = .project("work")
        #expect(model.startQuickAdd() == .opened)
        let draft = try #require(model.quickAdd)
        #expect(draft.project == "work")
        #expect(draft.status == "Ideas")
        #expect(draft.title == "")
        #expect(draft.error == nil)
        #expect(!draft.isSaving)
        #expect(model.page == .project("work"))
    }

    @Test("T03-16 Quick add on All Projects opens the first Project and its first Status")
    func startOnAllProjects() async throws {
        let model = try await makeTwoProjects()
        model.page = .all
        #expect(model.startQuickAdd() == .opened)
        #expect(model.page == .project("home"))
        #expect(model.quickAdd?.project == "home")
        #expect(model.quickAdd?.status == "To Do")
    }

    @Test("T03-16 Quick add without a Project needs a Project and changes nothing")
    func startWithoutAProject() async {
        let model = BoardModel(disk: BoardDisk(root: board.root))
        await model.start()
        #expect(model.isStarted)
        #expect(model.startQuickAdd() == .needsProject)
        #expect(model.quickAdd == nil)
        #expect(model.page == .all)
        #expect(model.actionError == nil)
        #expect(board.names(in: "") == guideFiles)
    }

    @Test("T03-16 The add button of a column keeps the title in the same Project, and starts empty in another")
    func startInAColumn() async throws {
        let model = try await makeTwoProjects()
        model.startQuickAdd(to: "Done", in: "home")
        #expect(model.quickAdd?.status == "Done")
        #expect(model.quickAdd?.title == "")
        model.quickAdd?.title = "Call mom"

        model.startQuickAdd(to: "In Progress", in: "home")
        #expect(model.quickAdd?.project == "home")
        #expect(model.quickAdd?.status == "In Progress")
        #expect(model.quickAdd?.title == "Call mom")

        model.startQuickAdd(to: "Ready", in: "work")
        #expect(model.quickAdd?.project == "work")
        #expect(model.quickAdd?.status == "Ready")
        #expect(model.quickAdd?.title == "")
    }

    @Test("T03-17 Close removes the draft and adds no Task")
    func close() async throws {
        let model = try await makeModel(board)
        let before = board.items()
        #expect(model.startQuickAdd() == .opened)
        model.quickAdd?.title = "Call mom"
        model.closeQuickAdd()
        #expect(model.quickAdd == nil)
        await model.submitQuickAdd()
        #expect(model.quickAdd == nil)
        #expect(model.tasks.count == 3)
        #expect(board.items() == before)

        #expect(model.startQuickAdd() == .opened)
        #expect(model.quickAdd?.title == "")
    }

    @Test("T03-17 Submit adds the Task at the top of the column of the draft and closes the draft")
    func submit() async throws {
        let model = try await makeModel(board)
        #expect(model.startQuickAdd() == .opened)
        model.quickAdd?.title = " Call mom "
        await model.submitQuickAdd()
        #expect(model.quickAdd == nil)
        #expect(model.actionError == nil)
        #expect(titles(model) == [["Call mom", "Task t1", "Task t2", "Task t3"], [], []])
        #expect(model.openTask.flatMap { model.tasks[$0]?.title } == "Call mom")

        model.startQuickAdd(to: "Done", in: "home")
        model.quickAdd?.title = "Old work"
        await model.submitQuickAdd()
        #expect(model.quickAdd == nil)
        #expect(titles(model) == [["Call mom", "Task t1", "Task t2", "Task t3"], [], ["Old work"]])
    }

    @Test("T03-17 Submit with a blank title does nothing, and the draft stays open", arguments: [
        "", "   ", "\u{85}\u{2028} \t",
    ])
    func submitABlankTitle(_ title: String) async throws {
        let model = try await makeModel(board)
        model.startQuickAdd(to: "In Progress", in: "home")
        model.quickAdd?.title = title
        let draft = try #require(model.quickAdd)
        let before = board.items()
        await model.submitQuickAdd()
        let after = try #require(model.quickAdd)
        #expect(after.title == title)
        #expect(after.status == "In Progress")
        #expect(after.error == nil)
        #expect(!after.isSaving)
        #expect(after.focusRequest == draft.focusRequest)
        #expect(model.actionError == nil)
        #expect(model.tasks.count == 3)
        #expect(board.items() == before)
    }

    @Test("T03-17 Close, the add button and a second submit change nothing during a save", .timeLimit(.minutes(1)))
    func changesDuringASave() async throws {
        _ = try await makeModel(board)
        let slow = SlowID()
        let model = BoardModel(disk: BoardDisk(root: board.root, newID: { slow.make($0) }))
        await model.start()
        #expect(model.startQuickAdd() == .opened)
        model.quickAdd?.title = "Call mom"

        let save = Task { await model.submitQuickAdd() }
        await slow.waitUntilAsked()
        #expect(model.quickAdd?.isSaving == true)
        model.closeQuickAdd()
        #expect(model.quickAdd?.title == "Call mom")
        model.startQuickAdd(to: "Done", in: "home")
        #expect(model.quickAdd?.status == "To Do")
        #expect(model.quickAdd?.title == "Call mom")
        #expect(model.quickAdd?.isSaving == true)
        let again = Task { await model.submitQuickAdd() }
        for _ in 0..<10 { await Task.yield() }

        slow.release()
        slow.release()
        await save.value
        await again.value
        #expect(model.quickAdd == nil)
        #expect(titles(model) == [["Call mom", "Task t1", "Task t2", "Task t3"], [], []])
        #expect(board.names(in: "home").count == 5)
    }

    private func add(_ title: String, by way: AddWay, to model: BoardModel) async {
        switch way {
        case .addTask:
            await model.addTask(titled: title, status: "To Do", in: "home")
        case .submitQuickAdd:
            model.startQuickAdd(to: "To Do", in: "home")
            model.quickAdd?.title = title
            await model.submitQuickAdd()
        }
    }

    private func addTask(
        by way: AddWay, filter: BoardFilter = BoardFilter(), duringSave change: @escaping (BoardModel) -> Void = { _ in }
    ) async throws -> (BoardModel, TaskKey) {
        _ = try await makeTwoProjects()
        board.write("work/w1.md", "---\ntitle: Task w1\nstatus: Ideas\n---\n")
        let step = SaveStep()
        let model = BoardModel(
            disk: BoardDisk(root: board.root, newID: { step.makeID($0) }), saveDelay: .seconds(60), changes: silentWatch
        )
        await model.start()
        try #require(model.page == .project("home"))
        let before = Set(model.tasks.keys)
        try #require(before.count == 4)
        model.filter = filter
        step.action = { [unowned model] in
            #expect(Set(model.tasks.keys) == before)
            change(model)
        }

        await add("Call mom", by: way, to: model)
        #expect(model.quickAdd == nil)
        try #require(step.runs == 1)

        let added = Set(model.tasks.keys).subtracting(before)
        try #require(added.count == 1)
        let key = try #require(added.first)
        #expect(key.project == "home")
        #expect(model.actionError == nil)
        #expect(board.read("home/\(key.id).md").contains("Call mom"))
        return (model, key)
    }

    @Test(
        "T08-28 A new Task does not open when the person changes to a different Project during the save",
        .timeLimit(.minutes(1)), arguments: AddWay.allCases, [nil, TaskKey(project: "work", id: "w1")]
    )
    func differentProjectDuringASave(way: AddWay, openTask: TaskKey?) async throws {
        let (model, _) = try await addTask(by: way) {
            $0.page = .project("work")
            $0.openTask = openTask
        }
        #expect(model.page == .project("work"))
        #expect(model.openTask == openTask)
        #expect(titles(model) == [["Call mom", "Task t1", "Task t2", "Task t3"], [], []])
    }

    @Test(
        "T08-28 A new Task opens when All Projects or its own Project shows at the end of the save",
        .timeLimit(.minutes(1)), arguments: AddWay.allCases, [
            [Page.all], [.project("home")], [.project("work"), .project("home")], [.project("work"), .all],
        ]
    )
    func ownProjectOrAllProjectsDuringASave(way: AddWay, pages: [Page]) async throws {
        let (model, key) = try await addTask(by: way) { model in
            for page in pages { model.page = page }
        }
        #expect(model.page == pages.last)
        #expect(model.openTask == key)
        #expect(titles(model) == [["Call mom", "Task t1", "Task t2", "Task t3"], [], []])
    }

    @Test(
        "T08-29 A new Task that the filter hides clears the filter, and its card shows",
        .timeLimit(.minutes(1)), arguments: AddWay.allCases, [
            BoardFilter(search: "milk"),
            BoardFilter(priority: .high),
            BoardFilter(tag: "Shop"),
            BoardFilter(search: "mom", priority: .high),
            BoardFilter(search: "mom", priority: Priority.none, tag: "Shop"),
            BoardFilter(search: "milk", priority: .high, tag: "Shop"),
        ]
    )
    func hiddenTaskClearsTheFilter(way: AddWay, filter: BoardFilter) async throws {
        let (model, key) = try await addTask(by: way, filter: filter)
        #expect(model.filter == BoardFilter())
        #expect(model.openTask == key)
        #expect(titles(model) == [["Call mom", "Task t1", "Task t2", "Task t3"], [], []])
    }

    @Test(
        "T08-29 A new Task that the filter hides clears the filter on All Projects too",
        .timeLimit(.minutes(1)), arguments: AddWay.allCases
    )
    func hiddenTaskClearsTheFilterOnAllProjects(way: AddWay) async throws {
        let (model, key) = try await addTask(by: way, filter: BoardFilter(search: "milk")) { $0.page = .all }
        #expect(model.filter == BoardFilter())
        #expect(model.sections().first { $0.id == "home" }?.tasks.contains { $0.id == key.id } == true)
    }

    @Test(
        "T08-29 A new Task that matches keeps the filter exactly",
        .timeLimit(.minutes(1)), arguments: AddWay.allCases, [
            BoardFilter(search: "MOM"),
            BoardFilter(search: " call \n"),
            BoardFilter(search: "mom", priority: Priority.none),
        ]
    )
    func matchingTaskKeepsTheFilter(way: AddWay, filter: BoardFilter) async throws {
        let (model, key) = try await addTask(by: way, filter: filter)
        #expect(model.filter == filter)
        #expect(model.openTask == key)
        #expect(titles(model) == [["Call mom"], [], []])
    }

    @Test(
        "T08-29 The filter stays when the person changes to a different Project during the save",
        .timeLimit(.minutes(1)), arguments: AddWay.allCases
    )
    func differentProjectKeepsTheFilter(way: AddWay) async throws {
        let filter = BoardFilter(search: "w1")
        let (model, _) = try await addTask(by: way, filter: filter) { $0.page = .project("work") }
        #expect(model.filter == filter)
        #expect(model.openTask == nil)
        #expect(titles(model, in: "work") == [["Task w1"], []])
    }

    @Test("T08-29 A failed save keeps the filter", arguments: AddWay.allCases)
    func failedSaveKeepsTheFilter(way: AddWay) async throws {
        let model = try await makeModel(board)
        let filter = BoardFilter(search: "t2", priority: Priority.none)
        model.filter = filter
        board.setPermissions(0o500, of: "home")
        defer { board.setPermissions(0o755, of: "home") }
        await add("Call mom", by: way, to: model)
        try #require((model.actionError ?? model.quickAdd?.error) != nil)
        #expect(model.filter == filter)
        #expect(titles(model) == [["Task t2"], [], []])
    }

    @Test("T08-29 A blank title keeps the filter", arguments: AddWay.allCases, ["", "  "])
    func blankTitleKeepsTheFilter(way: AddWay, title: String) async throws {
        let model = try await makeModel(board)
        let filter = BoardFilter(search: "t2", tag: "Shop")
        model.filter = filter
        await add(title, by: way, to: model)
        #expect(model.filter == filter)
        #expect(model.tasks.count == 3)
    }

    @Test("T03-32 Quick add before the start is not ready and changes nothing")
    func startBeforeTheFirstLoad() async throws {
        _ = try await makeModel(board)
        let before = board.items()
        let model = BoardModel(disk: BoardDisk(root: board.root))
        #expect(!model.isStarted)
        #expect(model.startQuickAdd() == .notReady)
        #expect(model.quickAdd == nil)
        #expect(model.page == .all)
        #expect(model.actionError == nil)
        #expect(board.items() == before)

        await model.start()
        #expect(model.isStarted)
        #expect(model.startQuickAdd() == .opened)
        #expect(model.quickAdd?.project == "home")
    }

    @Test("T03-32 Quick add is not ready while the first load runs", .timeLimit(.minutes(1)))
    func startDuringTheFirstLoad() async throws {
        _ = try await makeModel(board)
        let slow = SlowID()
        let disk = BoardDisk(root: board.root, newID: { slow.make($0) })
        let model = BoardModel(disk: disk)
        let other = Task { try await disk.createTask(titled: "Other", status: "To Do", order: 1, in: "home") }
        await slow.waitUntilAsked()

        let start = Task { await model.start() }
        for _ in 0..<10 { await Task.yield() }
        #expect(!model.isStarted)
        #expect(model.startQuickAdd() == .notReady)
        #expect(model.quickAdd == nil)
        #expect(model.page == .all)

        slow.release()
        _ = try await other.value
        await start.value
        #expect(model.isStarted)
        #expect(model.startQuickAdd() == .opened)
    }

    @Test("T03-32 A first load that ends with an error is also a start")
    func startWithALoadError() async {
        board.write("board", "A file")
        let model = BoardModel(disk: BoardDisk(root: board.root.appending(path: "board")))
        await model.start()
        #expect(model.loadError != nil)
        #expect(model.isStarted)
        #expect(model.startQuickAdd() == .needsProject)
        #expect(model.quickAdd == nil)
    }
}
