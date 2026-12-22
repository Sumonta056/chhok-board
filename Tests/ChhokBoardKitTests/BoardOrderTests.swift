import ChhokBoardKit
import Testing

private func column(_ orders: [Double?]) -> [BoardTask] {
    orders.enumerated().map { index, order in task("t\(index)", order) }
}

private func task(_ id: String, _ order: Double?) -> BoardTask {
    var task = BoardTask(id: id, title: "", status: "To Do")
    task.order = order
    return task
}

private func applying(_ orders: [String: Double], to column: [BoardTask], placing id: String) -> [BoardTask] {
    let tasks = column.contains { $0.id == id } ? column : column + [task(id, nil)]
    return BoardOrder.sorted(tasks.map { old in
        var new = old
        new.order = orders[old.id] ?? old.order
        return new
    })
}

private func sequence(_ column: [BoardTask], placing id: String, before next: String?) -> [String] {
    var ids = column.map(\.id).filter { $0 != id }
    ids.insert(id, at: next.flatMap(ids.firstIndex) ?? ids.endIndex)
    return ids
}

private let cards = [
    (id: "a", minY: 0.0, maxY: 100.0),
    (id: "b", minY: 108.0, maxY: 208.0),
    (id: "c", minY: 216.0, maxY: 416.0),
]

struct Placement: Sendable, CustomTestStringConvertible {
    let id: String
    let next: String?
    let orders: [Double?]
    let expected: [String: Double]

    init(_ id: String, before next: String?, in orders: [Double?], _ expected: [String: Double]) {
        self.id = id
        self.next = next
        self.orders = orders
        self.expected = expected
    }

    var testDescription: String {
        "\(id) before \(next ?? "the end") in \(orders.map { $0.map { "\($0)" } ?? "none" })"
    }
}

struct BoardOrderTests {
    @Test("T01-34 Tasks are sorted by order, and Tasks without order are last")
    func tasksWithoutOrderComeLast() {
        #expect(BoardOrder.sorted(column([nil, 5, 1])).map(\.id) == ["t2", "t1", "t0"])
        #expect(BoardOrder.sorted(column([0, -1000, 1500.5, nil, 1500.25])).map(\.id) == ["t1", "t0", "t4", "t2", "t3"])
        #expect(BoardOrder.sorted([]).isEmpty)
    }

    @Test("T01-34 Tasks with equal order and Tasks without order are sorted by ID", arguments: [
        ["a1", "b1", "c1", "d1", "e1"], ["e1", "d1", "c1", "b1", "a1"], ["c1", "e1", "a1", "d1", "b1"],
    ])
    func equalOrdersAreSortedByID(_ ids: [String]) {
        let orders: [String: Double] = ["b1": 1000, "d1": 1000, "e1": 500]
        let tasks = ids.map { task($0, orders[$0]) }
        #expect(BoardOrder.sorted(tasks).map(\.id) == ["e1", "b1", "d1", "a1", "c1"])
    }

    @Test("T01-35 A Task goes in the middle, one step lower, one step higher or to 1000", arguments: [
        Placement("new", before: "t1", in: [1000, 2000], ["new": 1500]),
        Placement("new", before: "t2", in: [1000, 2000, 2500, 9000], ["new": 2250]),
        Placement("new", before: "t1", in: [-1000, 500], ["new": -250]),
        Placement("new", before: "t0", in: [1000], ["new": 0]),
        Placement("new", before: "t0", in: [-500, 1000], ["new": -1500]),
        Placement("new", before: nil, in: [1000], ["new": 2000]),
        Placement("new", before: nil, in: [1000, 2500.5], ["new": 3500.5]),
        Placement("new", before: nil, in: [], ["new": 1000]),
    ])
    func usesTheMiddle(_ placement: Placement) {
        checkPlace(placement)
    }

    @Test("T01-35 A move in the same column changes only the moved Task", arguments: [
        Placement("t2", before: "t0", in: [1000, 2000, 3000], ["t2": 0]),
        Placement("t2", before: "t1", in: [1000, 2000, 3000], ["t2": 1500]),
        Placement("t0", before: "t2", in: [1000, 2000, 3000], ["t0": 2500]),
        Placement("t0", before: nil, in: [1000, 2000, 3000], ["t0": 4000]),
    ])
    func movesInTheSameColumn(_ placement: Placement) {
        checkPlace(placement)
    }

    @Test("T01-36 The column gets new numbers when there is no space", arguments: [
        Placement("new", before: "t1", in: [1, 1.0000001], ["t0": 1000, "new": 2000, "t1": 3000]),
        Placement("new", before: "t1", in: [5, 5], ["t0": 1000, "new": 2000, "t1": 3000]),
        Placement("new", before: "t2", in: [1000, 1500, 1500, 9000], ["t1": 2000, "new": 3000, "t2": 4000, "t3": 5000]),
        Placement("t2", before: "t1", in: [1, 1.0000001, 2000], ["t0": 1000, "t1": 3000]),
    ])
    func numbersAgainWithoutSpace(_ placement: Placement) {
        checkPlace(placement)
    }

    @Test("T01-36 The column gets new numbers when a neighbor has no order", arguments: [
        Placement("new", before: "t1", in: [1000, nil], ["new": 2000, "t1": 3000]),
        Placement("new", before: "t2", in: [1000, nil, nil], ["t1": 2000, "new": 3000, "t2": 4000]),
        Placement("new", before: "t0", in: [nil, nil], ["new": 1000, "t0": 2000, "t1": 3000]),
        Placement("new", before: nil, in: [1000, nil], ["t1": 2000, "new": 3000]),
        Placement("new", before: nil, in: [nil], ["t0": 1000, "new": 2000]),
    ])
    func numbersAgainWithoutOrder(_ placement: Placement) {
        checkPlace(placement)
    }

    @Test("T01-36 The other Tasks keep their numbers when the neighbors have space", arguments: [
        Placement("new", before: "t0", in: [1000, 1000, nil], ["new": 0]),
        Placement("new", before: "t1", in: [1000, 2000, nil], ["new": 1500]),
        Placement("new", before: nil, in: [1000, 1000], ["new": 2000]),
        Placement("new", before: "t1", in: [1, 1.5], ["new": 1.25]),
    ])
    func keepsTheOtherNumbers(_ placement: Placement) {
        checkPlace(placement)
    }

    @Test("T01-36 The sequence stays correct after 200 drops at the same place", arguments: ["t0", "t1", nil])
    func manyDropsAtTheSamePlace(_ next: String?) {
        var tasks = column([1000, 2000])
        for number in 0..<200 {
            let id = "n\(number)"
            let expected = sequence(tasks, placing: id, before: next)
            tasks = applying(BoardOrder.place(id, before: next, in: tasks), to: tasks, placing: id)
            #expect(tasks.map(\.id) == expected)
        }
    }

    @Test("T01-37 The next Task depends on the middle of each card", arguments: [
        (-20.0, "a"), (20, "a"), (49, "a"), (51, "b"), (60, "b"), (104, "b"), (157, "b"),
        (159, "c"), (220, "c"), (315, "c"), (317, nil), (410, nil), (900, nil),
    ] as [(Double, String?)])
    func findsTheSlot(_ y: Double, _ expected: String?) {
        #expect(BoardOrder.slot(at: y, frames: cards, dragging: "x") == expected)
    }

    @Test("T01-37 The dragged card is not the next Task", arguments: [
        ("a", 20.0, "b"), ("a", 150, "b"), ("a", 170, "c"),
        ("b", 20, "a"), ("b", 110, "c"), ("b", 200, "c"),
        ("c", 160, nil), ("c", 220, nil), ("c", 60, "b"),
    ] as [(String, Double, String?)])
    func skipsTheDraggedCard(_ id: String, _ y: Double, _ expected: String?) {
        #expect(BoardOrder.slot(at: y, frames: cards, dragging: id) == expected)
    }

    @Test("T01-37 A drop on the same card keeps the sequence", arguments: ["a", "b", "c"])
    func aDropOnTheSameCardKeepsTheSequence(_ id: String) throws {
        let card = try #require(cards.first { $0.id == id })
        let tasks = [task("a", 1000), task("b", 2000), task("c", 3000)]
        for y in [card.minY + 5, card.maxY - 5] {
            let next = BoardOrder.slot(at: y, frames: cards, dragging: id)
            let orders = BoardOrder.place(id, before: next, in: tasks)
            #expect(applying(orders, to: tasks, placing: id).map(\.id) == ["a", "b", "c"])
        }
    }

    private func checkPlace(_ placement: Placement, sourceLocation: SourceLocation = #_sourceLocation) {
        let tasks = column(placement.orders)
        let orders = BoardOrder.place(placement.id, before: placement.next, in: tasks)
        #expect(orders == placement.expected, sourceLocation: sourceLocation)
        #expect(
            applying(orders, to: tasks, placing: placement.id).map(\.id)
                == sequence(tasks, placing: placement.id, before: placement.next),
            sourceLocation: sourceLocation
        )
    }
}
