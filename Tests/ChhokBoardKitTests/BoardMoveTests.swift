import ChhokBoardKit
import Foundation
import Testing

private struct AgentChange: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let beforeTheMove: [[String]]
    let afterTheMove: [[String]]
    let action: @Sendable (TemporaryBoard) throws -> Void
}

private func text(_ id: String, _ status: String, _ order: Double?) -> String {
    let line = order.map { "order: \($0)\n" } ?? ""
    return "---\ntitle: Task \(id)\nstatus: \(status)\n\(line)---\n"
}

private func remove(_ id: String, from board: TemporaryBoard) throws {
    try FileManager.default.removeItem(at: board.root.appending(path: "home/\(id).md"))
}

private let agentChanges = [
    AgentChange(
        testDescription: "The next Task is now first",
        beforeTheMove: [["t1", "t3", "t2"], [], []],
        afterTheMove: [["t3", "t2", "t1"], [], []],
        action: { $0.write("home/t3.md", text("t3", "To Do", 500)) }
    ),
    AgentChange(
        testDescription: "The moved Task is now last",
        beforeTheMove: [["t2", "t1", "t3"], [], []],
        afterTheMove: [["t2", "t1", "t3"], [], []],
        action: { $0.write("home/t1.md", text("t1", "To Do", 4000)) }
    ),
    AgentChange(
        testDescription: "The next Task has a different Status",
        beforeTheMove: [["t2", "t1"], ["t3"], []],
        afterTheMove: [["t2", "t1"], ["t3"], []],
        action: { $0.write("home/t3.md", text("t3", "In Progress", 3000)) }
    ),
    AgentChange(
        testDescription: "The next Task is removed",
        beforeTheMove: [["t2", "t1"], [], []],
        afterTheMove: [["t2", "t1"], [], []],
        action: { try remove("t3", from: $0) }
    ),
    AgentChange(
        testDescription: "The moved Task is removed",
        beforeTheMove: [["t2", "t3"], [], []],
        afterTheMove: [["t2", "t3"], [], []],
        action: { try remove("t1", from: $0) }
    ),
]

private struct UnknownCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let known: [Double?]
    let unknown: [String: Double?]
    let expected: [String]
    let action: @MainActor @Sendable (BoardModel) -> Void
}

@MainActor
private func move(_ id: String, before next: String?, in model: BoardModel) {
    model.move(TaskKey(project: "home", id: id), to: "To Do", before: next)
}

@MainActor
private func nudge(_ id: String, _ direction: BoardModel.Direction, in model: BoardModel) {
    model.nudge(TaskKey(project: "home", id: id), direction)
}

private let possiblePlaces = [
    UnknownCase(
        testDescription: "Above an unknown Task without an order",
        known: [1000, 2000, 3000], unknown: ["u1": nil], expected: ["t1", "t2", "t3", "p1", "u1"],
        action: { move("p1", before: "u1", in: $0) }
    ),
    UnknownCase(
        testDescription: "Above an unknown Task when no file has an order",
        known: [nil, nil, nil], unknown: ["u1": nil], expected: ["t1", "t2", "t3", "p1", "u1"],
        action: { move("p1", before: "u1", in: $0) }
    ),
    UnknownCase(
        testDescription: "To the top when no file has an order",
        known: [nil, nil, nil], unknown: ["u1": nil], expected: ["t2", "t1", "t3", "u1"],
        action: { move("t2", before: "t1", in: $0) }
    ),
    UnknownCase(
        testDescription: "Down with the keyboard when no file has an order",
        known: [nil, nil, nil], unknown: ["u1": nil, "u2": nil], expected: ["t2", "t1", "t3", "u1", "u2"],
        action: { nudge("t1", .down, in: $0) }
    ),
    UnknownCase(
        testDescription: "Above an unknown Task between two Tasks",
        known: [1000, 2000, 3000], unknown: ["u1": 1500], expected: ["t1", "p1", "u1", "t2", "t3"],
        action: { move("p1", before: "u1", in: $0) }
    ),
    UnknownCase(
        testDescription: "Below an unknown Task between two Tasks",
        known: [1000, 2000, 3000], unknown: ["u1": 1500], expected: ["t1", "u1", "t3", "t2"],
        action: { move("t3", before: "t2", in: $0) }
    ),
    UnknownCase(
        testDescription: "Above an unknown Task at the top",
        known: [1000, 2000, 3000], unknown: ["u1": 500], expected: ["p1", "u1", "t1", "t2", "t3"],
        action: { move("p1", before: "u1", in: $0) }
    ),
    UnknownCase(
        testDescription: "Left with the keyboard, below an unknown Task with an order",
        known: [1000, 2000, 3000], unknown: ["u1": 4000], expected: ["t1", "t2", "t3", "u1", "p1"],
        action: { nudge("p1", .left, in: $0) }
    ),
    UnknownCase(
        testDescription: "Left with the keyboard, below an unknown Task with a very large order",
        known: [1000, 2000, 3000], unknown: ["u1": 1e17], expected: ["t1", "t2", "t3", "u1", "p1"],
        action: { nudge("p1", .left, in: $0) }
    ),
    UnknownCase(
        testDescription: "Below an unknown Task without space",
        known: [1000, 1000.0002, 3000], unknown: ["u1": 1000.0001], expected: ["t1", "u1", "p1", "t2", "t3"],
        action: { move("p1", before: "t2", in: $0) }
    ),
    UnknownCase(
        testDescription: "Above an unknown Task without space",
        known: [1000, 1000.0002, 3000], unknown: ["u1": 1000.0001], expected: ["t1", "p1", "u1", "t2", "t3"],
        action: { move("p1", before: "u1", in: $0) }
    ),
    UnknownCase(
        testDescription: "Above an unknown Task when all orders are equal",
        known: [7, 7, 7], unknown: ["u1": 7], expected: ["t2", "t1", "t3", "u1"],
        action: { move("t2", before: "t1", in: $0) }
    ),
    UnknownCase(
        testDescription: "Below an unknown Task when all orders are equal",
        known: [7, 7, 7], unknown: ["s1": 7], expected: ["s1", "t3", "t1", "t2"],
        action: { move("t3", before: "t1", in: $0) }
    ),
    UnknownCase(
        testDescription: "Between Tasks without an order, below an unknown Task with an order",
        known: [1000, nil, nil], unknown: ["u1": 9000], expected: ["t1", "u1", "t2", "p1", "t3"],
        action: { move("p1", before: "t3", in: $0) }
    ),
    UnknownCase(
        testDescription: "Up with the keyboard when a filter hides the unknown Task",
        known: [nil, nil, nil], unknown: ["u1": nil], expected: ["t1", "t3", "t2", "u1"],
        action: {
            $0.filter = BoardFilter(search: "Task t")
            nudge("t3", .up, in: $0)
            $0.filter = BoardFilter()
        }
    ),
]

private let impossiblePlaces = [
    UnknownCase(
        testDescription: "Left with the keyboard, below an unknown Task without an order",
        known: [1000, 2000, 3000], unknown: ["u1": nil], expected: ["t1", "t2", "t3", "p1"],
        action: { nudge("p1", .left, in: $0) }
    ),
    UnknownCase(
        testDescription: "Left with the keyboard when no file has an order",
        known: [nil, nil, nil], unknown: ["u1": nil], expected: ["t1", "t2", "t3", "p1"],
        action: { nudge("p1", .left, in: $0) }
    ),
    UnknownCase(
        testDescription: "To the end, below an unknown Task without an order",
        known: [1000, 2000, 3000], unknown: ["u1": nil], expected: ["t2", "t3", "t1"],
        action: { move("t1", before: nil, in: $0) }
    ),
    UnknownCase(
        testDescription: "Down with the keyboard, below an unknown Task without an order",
        known: [1000, 2000, 3000], unknown: ["u1": nil], expected: ["t1", "t2", "t3"],
        action: { nudge("t3", .down, in: $0) }
    ),
    UnknownCase(
        testDescription: "Between two unknown Tasks without an order",
        known: [1000, 2000, 3000], unknown: ["u1": nil, "u2": nil], expected: ["t1", "t2", "t3", "p1"],
        action: { move("p1", before: "u2", in: $0) }
    ),
    UnknownCase(
        testDescription: "Between two unknown Tasks with equal orders",
        known: [1000, 2000, 3000], unknown: ["u1": 1500, "u2": 1500], expected: ["t1", "p1", "t2", "t3"],
        action: { move("p1", before: "u2", in: $0) }
    ),
    UnknownCase(
        testDescription: "Below an unknown Task that is first when no file has an order",
        known: [nil, nil, nil], unknown: ["s1": nil], expected: ["t3", "t1", "t2"],
        action: { move("t3", before: "t1", in: $0) }
    ),
    UnknownCase(
        testDescription: "Below an unknown Task with the largest order",
        known: [1000, 2000, 3000], unknown: ["u1": .greatestFiniteMagnitude], expected: ["t1", "t2", "t3", "p1"],
        action: { nudge("p1", .left, in: $0) }
    ),
]

private let extremePlaces = [
    UnknownCase(
        testDescription: "To the end, below a very large order",
        known: [1000, 2000, 3000], unknown: ["u1": 1e19], expected: ["t1", "t2", "t3", "u1", "p1"],
        action: { move("p1", before: nil, in: $0) }
    ),
    UnknownCase(
        testDescription: "To the end, below a very large order and Tasks without an order",
        known: [1000, nil, nil], unknown: ["u1": 1e19], expected: ["t1", "u1", "t2", "t3", "p1"],
        action: { move("p1", before: nil, in: $0) }
    ),
    UnknownCase(
        testDescription: "To the top, above a very small order",
        known: [1000, 2000, 3000], unknown: ["u1": -1e19], expected: ["p1", "u1", "t1", "t2", "t3"],
        action: { move("p1", before: "u1", in: $0) }
    ),
    UnknownCase(
        testDescription: "Between a Task and an unknown Task with the same very small order",
        known: [-1e19, 2000, 3000], unknown: ["u1": -1e19], expected: ["t1", "p1", "u1", "t2", "t3"],
        action: { move("p1", before: "u1", in: $0) }
    ),
]

@MainActor
@Suite(.mainActorLimit) struct BoardMoveTests {
    private let board = TemporaryBoard()

    private func key(_ id: String, in project: String = "home") -> TaskKey {
        TaskKey(project: project, id: id)
    }

    private func cards(_ model: BoardModel) -> [[String]] {
        model.columns(of: "home").map { $0.tasks.map(\.id) }
    }

    private func restarted() async throws -> BoardModel {
        let model = BoardModel(disk: BoardDisk(root: board.root), saveDelay: .seconds(60))
        await model.start()
        try #require(model.loadError == nil)
        try #require(model.problems.isEmpty)
        return model
    }

    private func makeModel(adding files: [String: String]) async throws -> BoardModel {
        let model = try await ChhokBoardKitTests.makeModel(board)
        for (path, text) in files { board.write(path, text) }
        await model.reload()
        try #require(model.loadError == nil)
        try #require(model.problems.isEmpty)
        return model
    }

    private func makeModelWithTwoColumns() async throws -> BoardModel {
        try await makeModel(adding: [
            "home/p1.md": text("p1", "In Progress", 1000),
            "home/p2.md": text("p2", "In Progress", 2000),
        ])
    }

    private func contents() -> [String: Data] {
        board.items().compactMapValues(\.content)
    }

    private func changedFiles(since old: [String: Data]) -> [String] {
        let new = contents()
        return Set(old.keys).union(new.keys).filter { old[$0] != new[$0] }.sorted()
    }

    private func checkEverywhere(_ model: BoardModel, _ expected: [[String]]) async throws {
        #expect(cards(model) == expected)
        await model.flush()
        #expect(model.saveError == nil)
        #expect(!model.hasUnsavedEdits)
        #expect(cards(model) == expected)
        let onDisk = try await restarted()
        #expect(cards(onDisk) == expected)
    }

    @Test("T06-01 A move in one column gives the correct order on disk", arguments: [
        ("t1", "t3", ["t2", "t1", "t3"]),
        ("t1", nil, ["t2", "t3", "t1"]),
        ("t2", "t1", ["t2", "t1", "t3"]),
        ("t2", nil, ["t1", "t3", "t2"]),
        ("t3", "t1", ["t3", "t1", "t2"]),
        ("t3", "t2", ["t1", "t3", "t2"]),
    ] as [(String, String?, [String])])
    func movesInOneColumn(_ id: String, _ next: String?, _ expected: [String]) async throws {
        let model = try await ChhokBoardKitTests.makeModel(board)
        model.move(key(id), to: "To Do", before: next)
        #expect(model.tasks[key(id)]?.status == "To Do")
        try await checkEverywhere(model, [expected, [], []])
    }

    @Test("T06-02 A move to a different column gives the correct Status and order", arguments: [
        ("p1", ["t2", "p1", "p2"]),
        ("p2", ["p1", "t2", "p2"]),
        (nil, ["p1", "p2", "t2"]),
    ] as [(String?, [String])])
    func movesToADifferentColumn(_ next: String?, _ expected: [String]) async throws {
        let model = try await makeModelWithTwoColumns()
        model.move(key("t2"), to: "In Progress", before: next)
        #expect(model.tasks[key("t2")]?.status == "In Progress")
        try await checkEverywhere(model, [["t1", "t3"], expected, []])
        #expect(board.read("home/t2.md").contains("\nstatus: In Progress\n"))
    }

    @Test("T06-02 A move to a column without space gives the correct order and does not change a different Project")
    func movesToAColumnWithoutSpace() async throws {
        let model = try await makeModel(adding: [
            "home/p1.md": text("p1", "In Progress", 7),
            "home/p2.md": text("p2", "In Progress", 7),
            "work/project.md": "---\nname: Work\n---\n",
            "work/p1.md": text("p1", "In Progress", 7),
            "work/p2.md": text("p2", "In Progress", 7),
            "work/t2.md": text("t2", "To Do", 7),
        ])
        let before = contents()
        model.move(key("t2"), to: "In Progress", before: "p2")
        try await checkEverywhere(model, [["t1", "t3"], ["p1", "t2", "p2"], []])
        #expect(changedFiles(since: before).allSatisfy { $0.hasPrefix("home/") })
    }

    @Test("T06-03 A move to an empty column puts the Task there", arguments: ["In Progress", "Done"], ["t1", "t2"])
    func movesToAnEmptyColumn(_ status: String, _ id: String) async throws {
        let model = try await ChhokBoardKitTests.makeModel(board)
        model.move(key(id), to: status, before: nil)
        let rest = ["t1", "t2", "t3"].filter { $0 != id }
        try await checkEverywhere(model, status == "Done" ? [rest, [], [id]] : [rest, [id], []])
        #expect(board.read("home/\(id).md").contains("\nstatus: \(status)\n"))
    }

    @Test("T06-04 A move to its own position changes no file", arguments: [
        ("t1", "t1"), ("t1", "t2"), ("t2", "t2"), ("t2", "t3"), ("t3", "t3"), ("t3", nil),
    ] as [(String, String?)], [true, false])
    func movesToItsOwnPosition(_ move: (String, String?), _ hasOrder: Bool) async throws {
        let ids = ["t1", "t2", "t3"]
        let model = hasOrder
            ? try await ChhokBoardKitTests.makeModel(board)
            : try await makeModel(adding: Dictionary(uniqueKeysWithValues: ids.map {
                ("home/\($0).md", text($0, "To Do", nil))
            }))
        let before = board.items()
        model.move(key(move.0), to: "To Do", before: move.1)
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        #expect(cards(model) == [ids, [], []])
        #expect(board.items() == before)
    }

    @Test("T06-05 A normal move changes only the file of the moved Task", arguments: [
        ("t1", "To Do", "t3"),
        ("t1", "To Do", nil),
        ("t3", "To Do", "t1"),
        ("t2", "In Progress", "p1"),
        ("t2", "In Progress", "p2"),
        ("t2", "In Progress", nil),
        ("t2", "Done", nil),
    ] as [(String, String, String?)])
    func changesOneFile(_ id: String, _ status: String, _ next: String?) async throws {
        let model = try await makeModelWithTwoColumns()
        let before = contents()
        model.move(key(id), to: status, before: next)
        await model.flush()
        #expect(model.saveError == nil)
        #expect(changedFiles(since: before) == ["home/\(id).md"])
    }

    @Test("T06-06 A move with a filter keeps the position of the hidden Tasks", arguments: [
        ("t3", "t1", ["t3", "t1", "t2", "t4"]),
        ("t4", "t3", ["t1", "t2", "t4", "t3"]),
        ("t4", "t1", ["t4", "t1", "t2", "t3"]),
        ("t1", nil, ["t2", "t3", "t4", "t1"]),
    ] as [(String, String?, [String])], [true, false])
    func movesWithAFilter(_ move: (String, String?, [String]), _ hasSpace: Bool) async throws {
        var files: [String: String] = [:]
        for (index, id) in ["t1", "t2", "t3", "t4"].enumerated() {
            let order = hasSpace ? Double(index + 1) * 1000 : 7
            let file = text(id, "To Do", order)
            files["home/\(id).md"] = id == "t2" ? file : file.replacing("status:", with: "priority: high\nstatus:")
        }
        let model = try await makeModel(adding: files)
        let before = board.read("home/t2.md")
        model.filter = BoardFilter(priority: .high)
        try #require(cards(model) == [["t1", "t3", "t4"], [], []])

        model.move(key(move.0), to: "To Do", before: move.1)
        #expect(cards(model) == [move.2.filter { $0 != "t2" }, [], []])
        model.filter = BoardFilter()
        try await checkEverywhere(model, [move.2, [], []])
        if hasSpace { #expect(board.read("home/t2.md") == before) }
    }

    @Test("T06-06 A move to a different column with a filter keeps the position of the hidden Tasks")
    func movesToADifferentColumnWithAFilter() async throws {
        let model = try await makeModelWithTwoColumns()
        model.filter = BoardFilter(search: "Task t")
        try #require(cards(model) == [["t1", "t2", "t3"], [], []])
        model.move(key("t2"), to: "In Progress", before: nil)
        #expect(cards(model) == [["t1", "t3"], ["t2"], []])
        model.filter = BoardFilter()
        try await checkEverywhere(model, [["t1", "t3"], ["p1", "p2", "t2"], []])
    }

    @Test("T06-07 A moved Task with an unknown Status gets the new Status", arguments: [
        ("To Do", "t1", [["u1", "t1", "t2", "t3"], [], []]),
        ("To Do", "t3", [["t1", "t2", "u1", "t3"], [], []]),
        ("In Progress", nil, [["t1", "t2", "t3"], ["u1"], []]),
        ("Done", nil, [["t1", "t2", "t3"], [], ["u1"]]),
    ] as [(String, String?, [[String]])])
    func movesATaskWithAnUnknownStatus(_ status: String, _ next: String?, _ expected: [[String]]) async throws {
        let model = try await makeModel(adding: ["home/u1.md": text("u1", "Blocked", 4000)])
        try #require(model.hasUnknownStatus(key("u1")))
        model.move(key("u1"), to: status, before: next)
        #expect(!model.hasUnknownStatus(key("u1")))
        try await checkEverywhere(model, expected)
        #expect(board.read("home/u1.md").contains("\nstatus: \(status)\n"))
    }

    @Test("T06-07 A move beside a Task with an unknown Status does not change its file", arguments: [4000, nil])
    func movesBesideATaskWithAnUnknownStatus(_ order: Double?) async throws {
        let model = try await makeModel(adding: ["home/u1.md": text("u1", "Blocked", order)])
        let before = board.read("home/u1.md")
        model.move(key("t1"), to: "To Do", before: "u1")
        try await checkEverywhere(model, [["t2", "t3", "t1", "u1"], [], []])
        #expect(board.read("home/u1.md") == before)
    }

    @Test("T06-08 The order is correct after 100 moves to the same position", arguments: [0, 1, 2])
    func movesToTheSamePosition(_ position: Int) async throws {
        let model = try await ChhokBoardKitTests.makeModel(board)
        var expected = ["t1", "t2", "t3"]
        for _ in 0..<100 {
            let id = expected.remove(at: position == 2 ? 0 : 2)
            let next = position == 2 ? nil : expected[position]
            expected.insert(id, at: position)
            model.move(key(id), to: "To Do", before: next)
            try #require(cards(model) == [expected, [], []])
        }
        try await checkEverywhere(model, [expected, [], []])
    }

    @Test("T06-09 The order is the same after a restart", arguments: [1000, 0.0001])
    func orderIsTheSameAfterARestart(_ step: Double) async throws {
        var files: [String: String] = [:]
        for (index, id) in ["t1", "t2", "t3", "t4"].enumerated() {
            files["home/\(id).md"] = text(id, "To Do", 1000 + Double(index) * step)
        }
        let model = try await makeModel(adding: files)
        model.move(key("t4"), to: "To Do", before: "t2")
        model.move(key("t1"), to: "In Progress", before: nil)
        model.move(key("t3"), to: "In Progress", before: "t1")
        model.move(key("t1"), to: "To Do", before: "t2")
        try await checkEverywhere(model, [["t4", "t1", "t2"], ["t3"], []])

        let second = try await restarted()
        #expect(second.tasks == model.tasks)
    }

    @Test(
        "T06-10 A change by an Agent during a drag loses no Task",
        arguments: agentChanges, [true, false]
    )
    private func agentChangesTheBoard(_ change: AgentChange, _ isBeforeTheMove: Bool) async throws {
        let model = try await ChhokBoardKitTests.makeModel(board)
        if isBeforeTheMove {
            try change.action(board)
            await model.reload()
            model.move(key("t1"), to: "To Do", before: "t3")
        } else {
            model.move(key("t1"), to: "To Do", before: "t3")
            try change.action(board)
            await model.reload()
        }
        await model.flush()
        await model.reload()
        #expect(model.conflicts.isEmpty)
        let expected = isBeforeTheMove ? change.beforeTheMove : change.afterTheMove
        try await checkEverywhere(model, expected)
    }

    @Test("T06-10 A move to a Status that an Agent removed during the drag loses no Task")
    func agentRemovesTheStatus() async throws {
        let model = try await ChhokBoardKitTests.makeModel(board)
        board.write("home/project.md", "---\nname: Home\nstatuses:\n  - To Do | blue\n  - Done | green | closed\n---\n")
        await model.reload()
        model.move(key("t1"), to: "In Progress", before: nil)
        await model.flush()
        #expect(model.saveError == nil)
        let onDisk = try await restarted()
        #expect(cards(model).flatMap(\.self).sorted() == ["t1", "t2", "t3"])
        #expect(cards(onDisk).flatMap(\.self).sorted() == ["t1", "t2", "t3"])
    }

    @Test("T06-13 A Task that is moved into a closed Status is closed and is not in All Projects")
    func movesIntoAClosedStatus() async throws {
        let model = try await ChhokBoardKitTests.makeModel(board)
        try #require(model.openCount(of: nil) == 3)
        model.move(key("t2"), to: "Done", before: nil)
        try await checkEverywhere(model, [["t1", "t3"], [], ["t2"]])
        let onDisk = try await restarted()
        for board in [model, onDisk] {
            #expect(board.columns(of: "home").last?.status.closed == true)
            #expect(board.sections().flatMap(\.tasks).map(\.id) == ["t1", "t3"])
            #expect(board.openCount(of: nil) == 2)
            #expect(board.openCount(of: "home") == 2)
        }
    }

    @Test("T06-20 A move to a Status that the Project does not have changes nothing", arguments: [
        "Blocked", "Later", "in progress", "",
    ], [("t2", "t1"), ("t1", nil), ("u1", "t1"), ("u1", nil)] as [(String, String?)])
    func movesToAMissingStatus(_ status: String, _ move: (String, String?)) async throws {
        let model = try await makeModel(adding: ["home/u1.md": text("u1", "Blocked", nil)])
        let tasks = model.tasks
        let before = board.items()
        model.move(key(move.0), to: status, before: move.1)
        #expect(model.tasks == tasks)
        #expect(!model.hasUnsavedEdits)
        try await checkEverywhere(model, [["t1", "t2", "t3", "u1"], [], []])
        #expect(board.items() == before)
    }

    @Test("T06-21 A move of a Task that does not exist changes nothing and makes no file", arguments: [
        TaskKey(project: "home", id: "x1"), TaskKey(project: "work", id: "t1"),
    ], [("To Do", "t1"), ("To Do", nil), ("Done", nil)] as [(String, String?)])
    func movesAMissingTask(_ missing: TaskKey, _ target: (String, String?)) async throws {
        let model = try await makeModel(adding: Dictionary(uniqueKeysWithValues: ["t1", "t2", "t3"].map {
            ("home/\($0).md", text($0, "To Do", nil))
        }))
        let tasks = model.tasks
        let before = board.items()
        model.move(missing, to: target.0, before: target.1)
        #expect(model.tasks == tasks)
        #expect(!model.hasUnsavedEdits)
        try await checkEverywhere(model, [["t1", "t2", "t3"], [], []])
        #expect(board.items() == before)
    }

    @Test("T06-22 A Task with an unknown Status gets the Status of the first column at its own position", arguments: [
        (500, "u1", ["u1", "t1", "t2", "t3"]),
        (500, "t1", ["u1", "t1", "t2", "t3"]),
        (1500, "u1", ["t1", "u1", "t2", "t3"]),
        (1500, "t2", ["t1", "u1", "t2", "t3"]),
        (4000, "u1", ["t1", "t2", "t3", "u1"]),
        (4000, nil, ["t1", "t2", "t3", "u1"]),
        (nil, nil, ["t1", "t2", "t3", "u1"]),
    ] as [(Double?, String?, [String])])
    func dropsAnUnknownStatusAtItsOwnPosition(
        _ order: Double?, _ next: String?, _ expected: [String]
    ) async throws {
        let model = try await makeModel(adding: ["home/u1.md": text("u1", "Blocked", order)])
        try #require(cards(model) == [expected, [], []])
        let before = contents()
        model.move(key("u1"), to: "To Do", before: next)
        #expect(!model.hasUnknownStatus(key("u1")))
        try await checkEverywhere(model, [expected, [], []])
        #expect(board.read("home/u1.md").contains("\nstatus: To Do\n"))
        #expect(changedFiles(since: before) == ["home/u1.md"])
    }

    @Test("T06-23 A drop at its own visible position with a filter changes no file", arguments: [
        ("t2", "t2"), ("t2", "t4"), ("t4", "t4"), ("t4", nil),
    ] as [(String, String?)], [true, false])
    func dropsAtItsOwnVisiblePosition(_ move: (String, String?), _ hasOrder: Bool) async throws {
        let ids = ["t1", "t2", "t3", "t4", "t5"]
        var files: [String: String] = [:]
        for (index, id) in ids.enumerated() {
            let file = text(id, "To Do", hasOrder ? Double(index + 1) * 1000 : nil)
            let isVisible = ["t2", "t4"].contains(id)
            files["home/\(id).md"] = isVisible ? file.replacing("status:", with: "priority: high\nstatus:") : file
        }
        let model = try await makeModel(adding: files)
        model.filter = BoardFilter(priority: .high)
        try #require(cards(model) == [["t2", "t4"], [], []])
        let before = board.items()

        model.move(key(move.0), to: "To Do", before: move.1)
        #expect(!model.hasUnsavedEdits)
        #expect(cards(model) == [["t2", "t4"], [], []])
        model.filter = BoardFilter()
        try await checkEverywhere(model, [ids, [], []])
        #expect(board.items() == before)
    }

    @Test("T06-24 A Status that an Agent changes before the move is saved is a conflict", arguments: [true, false])
    func agentChangesTheStatusBeforeTheSave(_ reloads: Bool) async throws {
        let model = try await ChhokBoardKitTests.makeModel(board)
        model.move(key("t2"), to: "Done", before: nil)
        let mine = try #require(model.tasks[key("t2")])
        board.write("home/t2.md", text("t2", "In Progress", 2000))
        if reloads { await model.reload() }
        await model.flush()

        let conflict = try #require(model.conflicts[key("t2")])
        #expect(conflict.key == key("t2"))
        #expect(conflict.fields == [.status])
        #expect(conflict.mine == mine)
        #expect(conflict.mine.status == "Done")
        #expect(conflict.theirs.status == "In Progress")
        #expect(conflict.mineText.contains("\nstatus: Done\n"))
        try await checkEverywhere(model, [["t1", "t3"], ["t2"], []])
        #expect(board.read("home/t2.md").contains("\nstatus: In Progress\n"))
        #expect(model.conflicts == [key("t2"): conflict])
    }

    @Test("T06-01 A keyboard move up or down goes one position", arguments: [
        ("t1", .down, ["t2", "t1", "t3"]),
        ("t2", .down, ["t1", "t3", "t2"]),
        ("t2", .up, ["t2", "t1", "t3"]),
        ("t3", .up, ["t1", "t3", "t2"]),
    ] as [(String, BoardModel.Direction, [String])], [true, false])
    func nudgeMovesInAColumn(
        _ move: (String, BoardModel.Direction, [String]), _ hasOrder: Bool
    ) async throws {
        let model = hasOrder
            ? try await ChhokBoardKitTests.makeModel(board)
            : try await makeModel(adding: Dictionary(uniqueKeysWithValues: ["t1", "t2", "t3"].map {
                ("home/\($0).md", text($0, "To Do", nil))
            }))
        model.nudge(key(move.0), move.1)
        try await checkEverywhere(model, [move.2, [], []])
    }

    @Test("T06-02 A keyboard move left or right goes to the end of the next column", arguments: [
        ("t1", .right, [["t2", "t3"], ["p1", "p2", "t1"], ["d1"]]),
        ("t3", .right, [["t1", "t2"], ["p1", "p2", "t3"], ["d1"]]),
        ("p1", .right, [["t1", "t2", "t3"], ["p2"], ["d1", "p1"]]),
        ("p1", .left, [["t1", "t2", "t3", "p1"], ["p2"], ["d1"]]),
        ("d1", .left, [["t1", "t2", "t3"], ["p1", "p2", "d1"], []]),
    ] as [(String, BoardModel.Direction, [[String]])])
    func nudgeChangesTheStatus(
        _ id: String, _ direction: BoardModel.Direction, _ expected: [[String]]
    ) async throws {
        let model = try await makeModelWithThreeColumns()
        model.nudge(key(id), direction)
        try await checkEverywhere(model, expected)
    }

    @Test("T06-03 A keyboard move to an empty column puts the Task there")
    func nudgeRightChangesStatus() async throws {
        let model = try await ChhokBoardKitTests.makeModel(board)
        model.nudge(key("t1"), .right)
        try await checkEverywhere(model, [["t2", "t3"], ["t1"], []])
        #expect(board.read("home/t1.md").contains("\nstatus: In Progress\n"))
    }

    @Test("T06-07 A keyboard move of a Task with an unknown Status gives it the Status of its new column", arguments: [
        (.right, "In Progress", [["t1", "t2", "t3"], ["p1", "p2", "u1"], ["d1"]]),
        (.up, "To Do", [["u1", "t1", "t2", "t3"], ["p1", "p2"], ["d1"]]),
        (.down, "To Do", [["t1", "t2", "u1", "t3"], ["p1", "p2"], ["d1"]]),
    ] as [(BoardModel.Direction, String, [[String]])])
    func nudgeOfAnUnknownStatus(
        _ direction: BoardModel.Direction, _ status: String, _ expected: [[String]]
    ) async throws {
        let model = try await makeModelWithThreeColumns(adding: ["home/u1.md": text("u1", "Blocked", 1500)])
        try #require(cards(model)[0] == ["t1", "u1", "t2", "t3"])
        model.nudge(key("u1"), direction)
        try await checkEverywhere(model, expected)
        #expect(board.read("home/u1.md").contains("\nstatus: \(status)\n"))
    }

    @Test("T06-11 A keyboard move at an edge changes nothing", arguments: [
        ("t1", .up), ("t3", .down), ("t1", .left), ("t2", .left), ("t3", .left),
        ("p1", .up), ("p2", .down), ("d1", .up), ("d1", .down), ("d1", .right),
    ] as [(String, BoardModel.Direction)])
    func nudgeAtTheEdgeDoesNothing(_ id: String, _ direction: BoardModel.Direction) async throws {
        let model = try await makeModelWithThreeColumns()
        try await checkNudgeChangesNothing(model, key(id), direction)
    }

    @Test("T06-11 A keyboard move at an edge keeps an unknown Status", arguments: [
        (500, .up), (500, .left), (1500, .left), (4000, .down), (4000, .left), (nil, .down),
    ] as [(Double?, BoardModel.Direction)])
    func nudgeOfAnUnknownStatusAtTheEdge(_ order: Double?, _ direction: BoardModel.Direction) async throws {
        let model = try await makeModelWithThreeColumns(adding: ["home/u1.md": text("u1", "Blocked", order)])
        try await checkNudgeChangesNothing(model, key("u1"), direction)
        #expect(model.hasUnknownStatus(key("u1")))
    }

    @Test("T06-11 Repeated keyboard moves stop at the edges")
    func manyNudgesStopAtTheEdges() async throws {
        let model = try await ChhokBoardKitTests.makeModel(board)
        for _ in 0..<5 { model.nudge(key("t1"), .down) }
        #expect(cards(model) == [["t2", "t3", "t1"], [], []])
        for _ in 0..<5 { model.nudge(key("t1"), .up) }
        #expect(cards(model) == [["t1", "t2", "t3"], [], []])
        for _ in 0..<5 { model.nudge(key("t1"), .right) }
        #expect(cards(model) == [["t2", "t3"], [], ["t1"]])
        for _ in 0..<5 { model.nudge(key("t1"), .left) }
        try await checkEverywhere(model, [["t2", "t3", "t1"], [], []])
    }

    @Test("T06-12 A keyboard move with a filter goes one visible position", arguments: [
        ("v1", .down, ["v2", "v1", "v3"]),
        ("v2", .down, ["v1", "v3", "v2"]),
        ("v2", .up, ["v2", "v1", "v3"]),
        ("v3", .up, ["v1", "v3", "v2"]),
    ] as [(String, BoardModel.Direction, [String])], [true, false])
    func nudgeWithAFilter(_ move: (String, BoardModel.Direction, [String]), _ hasSpace: Bool) async throws {
        let model = try await makeModelWithHiddenTasks(hasSpace: hasSpace)
        model.nudge(key(move.0), move.1)
        #expect(cards(model) == [move.2, [], []])
        await model.flush()
        #expect(model.saveError == nil)
        #expect(cards(model) == [move.2, [], []])
        model.filter = BoardFilter()
        for shown in [model, try await restarted()] {
            let ids = cards(shown)[0]
            #expect(ids.filter { $0.hasPrefix("v") } == move.2)
            #expect(ids.filter { $0.hasPrefix("h") } == ["h1", "h2", "h3", "h4"])
        }
    }

    @Test("T06-11 T06-12 A keyboard move at a visible edge with a filter changes nothing", arguments: [
        ("v1", .up), ("v3", .down), ("v2", .left),
    ] as [(String, BoardModel.Direction)], [true, false])
    func nudgeAtAVisibleEdge(_ move: (String, BoardModel.Direction), _ hasSpace: Bool) async throws {
        let model = try await makeModelWithHiddenTasks(hasSpace: hasSpace)
        try await checkNudgeChangesNothing(model, key(move.0), move.1)
        model.filter = BoardFilter()
        #expect(cards(model) == [["h1", "v1", "h2", "v2", "h3", "v3", "h4"], [], []])
    }

    @Test("T06-12 A keyboard move to a different column with a filter goes after the hidden Tasks")
    func nudgeRightWithAFilter() async throws {
        let model = try await makeModelWithThreeColumns()
        model.filter = BoardFilter(search: "Task t")
        model.nudge(key("t2"), .right)
        #expect(cards(model) == [["t1", "t3"], ["t2"], []])
        model.filter = BoardFilter()
        try await checkEverywhere(model, [["t1", "t3"], ["p1", "p2", "t2"], ["d1"]])
    }

    @Test("T06-21 A keyboard move of a Task that does not exist changes nothing", arguments: [
        TaskKey(project: "home", id: "x1"), TaskKey(project: "work", id: "t1"),
    ], [.up, .down, .left, .right] as [BoardModel.Direction])
    func nudgeOfAMissingTask(_ missing: TaskKey, _ direction: BoardModel.Direction) async throws {
        let model = try await ChhokBoardKitTests.makeModel(board)
        try await checkNudgeChangesNothing(model, missing, direction)
    }

    @Test("T06-25 A keyboard move of a Task that the filter hides changes nothing", arguments: [
        .up, .down, .left, .right,
    ] as [BoardModel.Direction])
    func nudgeOfAHiddenTask(_ direction: BoardModel.Direction) async throws {
        let model = try await makeModelWithThreeColumns(adding: [
            "home/p2.md": text("p2", "In Progress", 2000).replacing("Task p2", with: "Hidden"),
            "home/p3.md": text("p3", "In Progress", 3000),
        ])
        model.filter = BoardFilter(search: "Task")
        try #require(cards(model) == [["t1", "t2", "t3"], ["p1", "p3"], ["d1"]])
        try await checkNudgeChangesNothing(model, key("p2"), direction)
        model.filter = BoardFilter()
        #expect(cards(model) == [["t1", "t2", "t3"], ["p1", "p2", "p3"], ["d1"]])
    }

    @Test("T06-32 A move beside an unknown Status gets its exact place without a change of that file", arguments: possiblePlaces)
    private func movesToThePossiblePlace(_ example: UnknownCase) async throws {
        try await checkMoveBesideUnknownTasks(example) { $0 }
    }

    @Test("T06-32 A move to a place that needs a change of an unknown Task goes among the known Tasks", arguments: impossiblePlaces)
    private func movesAmongTheKnownTasks(_ example: UnknownCase) async throws {
        try await checkMoveBesideUnknownTasks(example) { ids in ids.filter { example.unknown[$0] == nil } }
    }

    @Test("T06-32 A move of an unknown Task does not change the file of a different unknown Task", arguments: [
        ([1000, 2000, 3000], nil), ([nil, nil, nil], nil), ([1000, 2000, 3000], 4000), ([7, 7, 7], 7),
    ] as [([Double?], Double?)])
    func movesAnUnknownTaskBesideAnUnknownTask(_ known: [Double?], _ order: Double?) async throws {
        let model = try await makeModelWithUnknownTasks(known, ["u1": order, "u2": order])
        try #require(cards(model)[0] == ["t1", "t2", "t3", "u1", "u2"])
        let before = board.read("home/u1.md")
        model.move(key("u2"), to: "To Do", before: "t1")
        try await checkEverywhere(model, [["u2", "t1", "t2", "t3", "u1"], ["p1"], []])
        #expect(board.read("home/u1.md") == before)
        #expect(board.read("home/u2.md").contains("\nstatus: To Do\n"))
        #expect(model.tasks[key("u2")]?.order != nil)
    }

    @Test("T06-35 A move beside an unknown Task with an extreme order gets its exact place", arguments: extremePlaces)
    private func movesBesideAnExtremeOrder(_ example: UnknownCase) async throws {
        try await checkMoveBesideUnknownTasks(example) { $0 }
    }

    private func checkMoveBesideUnknownTasks(
        _ example: UnknownCase, shown: ([String]) -> [String]
    ) async throws {
        let model = try await makeModelWithUnknownTasks(example.known, example.unknown)
        let before = contents()
        example.action(model)
        #expect(shown(cards(model)[0]) == example.expected)
        await model.flush()
        #expect(model.saveError == nil)
        for board in [model, try await restarted()] {
            #expect(shown(cards(board)[0]) == example.expected)
            #expect(board.tasks.count == 4 + example.unknown.count)
        }
        let changed = changedFiles(since: before)
        for id in example.unknown.keys { #expect(!changed.contains("home/\(id).md")) }
    }

    private func makeModelWithUnknownTasks(
        _ known: [Double?], _ unknown: [String: Double?]
    ) async throws -> BoardModel {
        var files = ["home/p1.md": text("p1", "In Progress", 1000)]
        for (index, order) in known.enumerated() { files["home/t\(index + 1).md"] = text("t\(index + 1)", "To Do", order) }
        for (id, order) in unknown { files["home/\(id).md"] = text(id, "Blocked", order) }
        return try await makeModel(adding: files)
    }

    private func makeModelWithThreeColumns(adding files: [String: String] = [:]) async throws -> BoardModel {
        try await makeModel(adding: files.merging([
            "home/p1.md": text("p1", "In Progress", 1000),
            "home/p2.md": text("p2", "In Progress", 2000),
            "home/d1.md": text("d1", "Done", 1000),
        ]) { first, _ in first })
    }

    private func makeModelWithHiddenTasks(hasSpace: Bool) async throws -> BoardModel {
        _ = try await ChhokBoardKitTests.makeModel(board)
        for id in ["t1", "t2", "t3"] { try remove(id, from: board) }
        for (index, id) in ["h1", "v1", "h2", "v2", "h3", "v3", "h4"].enumerated() {
            let file = text(id, "To Do", 1000 + Double(index) * (hasSpace ? 1000 : 0.0001))
            let isVisible = id.hasPrefix("v")
            board.write(
                "home/\(id).md",
                isVisible ? file.replacing("status:", with: "priority: high\nstatus:") : file
            )
        }
        let model = try await restarted()
        model.filter = BoardFilter(priority: .high)
        try #require(cards(model) == [["v1", "v2", "v3"], [], []])
        return model
    }

    private func checkNudgeChangesNothing(
        _ model: BoardModel, _ key: TaskKey, _ direction: BoardModel.Direction
    ) async throws {
        let tasks = model.tasks
        let columns = cards(model)
        let before = board.items()
        model.nudge(key, direction)
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        #expect(model.tasks == tasks)
        #expect(cards(model) == columns)
        #expect(board.items() == before)
    }
}
