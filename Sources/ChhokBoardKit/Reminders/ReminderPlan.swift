import Foundation

public struct Reminder: Equatable, Sendable {
    public let key: TaskKey
    public let title: String
    public let project: String
    public let date: Date

    public var id: String { "\(key.project)/\(key.id)" }

    public init(key: TaskKey, title: String, project: String, date: Date) {
        self.key = key
        self.title = title
        self.project = project
        self.date = date
    }

    public static func key(of id: String) -> TaskKey? {
        let parts = id.split(separator: "/", maxSplits: 1).map(String.init)
        return parts.count == 2 ? TaskKey(project: parts[0], id: parts[1]) : nil
    }
}

public enum ReminderPlan {
    public static func reminders(
        tasks: [TaskKey: BoardTask], projects: [BoardProject], now: Date, calendar: Calendar, limit: Int = 64
    ) -> [Reminder] {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let projects = Dictionary(projects.map { ($0.id, $0) }) { first, _ in first }
        let reminders = tasks.compactMap { key, task -> Reminder? in
            guard let due = task.due, let project = projects[key.project],
                  project.status(named: task.status)?.closed != true,
                  let date = gregorian.date(from: DateComponents(
                      year: due.day.year, month: due.day.month, day: due.day.day,
                      hour: due.remind.hour, minute: due.remind.minute
                  )), date > now
            else { return nil }
            return Reminder(key: key, title: task.title, project: project.name, date: date)
        }
        return Array(reminders.sorted { ($0.date, $0.id) < ($1.date, $1.id) }.prefix(limit))
    }

    public static func changes(
        from pending: [String: Reminder?], to planned: [Reminder], now: Date
    ) -> (removed: [String], added: [Reminder]) {
        let ids = Set(planned.map(\.id))
        let removed = pending.filter { id, reminder in
            guard !ids.contains(id) else { return false }
            guard let date = reminder?.date else { return true }
            let isShowingNow = date <= now && date > now.addingTimeInterval(-60)
            return !isShowingNow
        }
        return (removed.keys.sorted(), planned.filter { pending[$0.id] != $0 })
    }
}
