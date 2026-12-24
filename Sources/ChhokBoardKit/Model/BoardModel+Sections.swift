import Foundation

public struct ProjectSection: Identifiable, Sendable {
    public let project: BoardProject
    public let tasks: [BoardTask]

    public var id: String { project.id }
}

extension BoardModel {
    public var allTags: [String] {
        var seen: Set<String> = []
        return Set(tasks.values.flatMap(\.tags))
            .sorted()
            .filter { seen.insert($0.lowercased()).inserted }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    public func sections() -> [ProjectSection] {
        projects.compactMap { project in
            let open = columns(of: project.id).filter { !$0.status.closed }.flatMap(\.tasks)
            return open.isEmpty ? nil : ProjectSection(project: project, tasks: open.sorted(by: Self.isMoreUrgent))
        }
    }

    func updateTagFilter() {
        guard drafts.isEmpty, let tag = filter.tag else { return }
        let known = allTags.first { BoardFilter.isSameTag($0, tag) }
        let isInBrokenFile = brokenTasks.values.contains { $0.tags.contains { BoardFilter.isSameTag($0, tag) } }
        if known != nil || !isInBrokenFile { filter.tag = known }
    }

    func closeTaskOfOtherProject() {
        guard case .project(let id) = page, let openTask, openTask.project != id else { return }
        self.openTask = nil
    }

    private static func isMoreUrgent(_ left: BoardTask, _ right: BoardTask) -> Bool {
        if left.priority != right.priority { return left.priority < right.priority }
        switch (left.due?.day, right.due?.day) {
        case let (first?, second?) where first != second: return first < second
        case (_?, nil): return true
        case (nil, _?): return false
        default: return BoardOrder.isBefore(left, right)
        }
    }
}
