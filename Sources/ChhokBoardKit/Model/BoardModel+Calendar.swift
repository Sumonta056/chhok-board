public struct ProjectCalendar: Sendable {
    public let days: [Day: [BoardTask]]
    public let withoutDay: [BoardTask]
}

extension BoardModel {
    public func calendar(of project: String) -> ProjectCalendar {
        let columns = columns(of: project)
        let dated = columns.flatMap(\.tasks).filter { $0.due != nil }
        return ProjectCalendar(
            days: Dictionary(grouping: dated) { $0.due?.day ?? .first },
            withoutDay: columns.filter { !$0.status.closed }.flatMap(\.tasks).filter { $0.due == nil }
        )
    }

    public func busyDays(besides key: TaskKey) -> Set<Day> {
        guard let project = project(key.project) else { return [] }
        return Set(tasks.compactMap { other, task in
            guard other.project == key.project, other != key, project.status(named: task.status)?.closed != true else { return nil }
            return task.due?.day
        })
    }

    public func startQuickAdd(on day: Day, in id: String) {
        guard let status = project(id)?.statuses.first else { return }
        startQuickAdd(to: status.name, in: id, due: day)
    }
}
