public enum Priority: String, CaseIterable, Comparable, Sendable {
    case urgent, high, normal, low, none

    private var rank: Int {
        switch self {
        case .urgent: 0
        case .high: 1
        case .normal: 2
        case .low: 3
        case .none: 4
        }
    }

    public static func < (first: Priority, second: Priority) -> Bool {
        first.rank < second.rank
    }
}

public struct ChecklistItem: Hashable, Sendable {
    public var text: String
    public var done: Bool

    public init(text: String, done: Bool) {
        self.text = text
        self.done = done
    }
}

public struct BoardTask: Equatable, Identifiable, Sendable {
    public let id: String
    public var title: String
    public var status: String
    public var priority = Priority.none
    public var tags: [String] = []
    public var due: Due?
    public var order: Double?
    public internal(set) var number: Int?
    public var checklist: [ChecklistItem] = []
    public var description = ""

    public init(id: String, title: String, status: String) {
        self.id = id
        self.title = title
        self.status = status
    }

    public var name: String { "Task : \(number.map { $0 < 10 ? "0\($0)" : "\($0)" } ?? id)" }

    public func isLate(today: Day, closed: Bool) -> Bool {
        guard let due else { return false }
        return !closed && due.day < today
    }

    public static func newID(avoiding used: Set<String>) -> String {
        let used = Set(used.map { $0.lowercased() })
        var pairs = 2
        while true {
            for _ in 0..<50 {
                let id = randomID(pairs: pairs)
                if !used.contains(id) { return id }
            }
            pairs += 1
        }
    }

    private static func randomID(pairs: Int) -> String {
        let letters = "abcdefghijklmnopqrstuvwxyz"
        return (0..<pairs).map { _ in "\(letters.randomElement()!)\(Int.random(in: 0...9))" }.joined()
    }
}
