import Foundation

public struct BoardFilter: Equatable, Sendable {
    public var search: String, priority: Priority?, tag: String?

    public init(search: String = "", priority: Priority? = nil, tag: String? = nil) {
        self.search = search
        self.priority = priority
        self.tag = tag
    }

    public func matches(_ task: BoardTask) -> Bool {
        matchesPriority(task) && matchesTag(task) && matchesSearch(task)
    }

    static func isSameTag(_ first: String, _ second: String) -> Bool {
        first.lowercased() == second.lowercased()
    }

    private func matchesPriority(_ task: BoardTask) -> Bool {
        priority == nil || priority == task.priority
    }

    private func matchesTag(_ task: BoardTask) -> Bool {
        guard let tag else { return true }
        return task.tags.contains { Self.isSameTag($0, tag) }
    }

    private func matchesSearch(_ task: BoardTask) -> Bool {
        let text = search.trimmingCharacters(in: .whitespaces.union(.newlines))
        return text.isEmpty
            || ([task.number == nil ? "" : task.name, task.title, task.description] + task.tags).contains { $0.localizedStandardContains(text) }
    }
}
