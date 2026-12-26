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
        nearest(openReminders(tasks: tasks, projects: projects, calendar: calendar).filter { $0.date > now }, limit: limit)
    }

    public static func changes(
        from pending: [String: Reminder?], tasks: [TaskKey: BoardTask], projects: [BoardProject], now: Date,
        calendar: Calendar, limit: Int = 64, isBroken: (TaskKey) -> Bool
    ) -> (removed: [String], added: [Reminder]) {
        let open = openReminders(tasks: tasks, projects: projects, calendar: calendar)
        let dates = Dictionary(open.map { ($0.id, $0.date) }) { first, _ in first }
        let shownProjects = Set(projects.map(\.id))
        let kept = pending.values.compactMap(\.self).filter { reminder in
            let isShown = tasks[reminder.key] != nil && shownProjects.contains(reminder.key.project)
            if !isShown { return isBroken(reminder.key) }
            return reminder.date <= now && dates[reminder.id] == reminder.date
        }
        let requests = nearest(kept + open.filter { $0.date > now }, limit: limit)
        let ids = Set(requests.map(\.id))
        return (pending.keys.filter { !ids.contains($0) }.sorted(), requests.filter { pending[$0.id] != $0 })
    }

    private static func openReminders(
        tasks: [TaskKey: BoardTask], projects: [BoardProject], calendar: Calendar
    ) -> [Reminder] {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let projects = Dictionary(projects.map { ($0.id, $0) }) { first, _ in first }
        return tasks.compactMap { key, task in
            guard let due = task.due, let project = projects[key.project],
                  project.status(named: task.status)?.closed != true,
                  let date = gregorian.date(from: DateComponents(
                      year: due.day.year, month: due.day.month, day: due.day.day,
                      hour: due.remind.hour, minute: due.remind.minute
                  ))
            else { return nil }
            return Reminder(key: key, title: task.title, project: project.name, date: date)
        }
    }

    private static func nearest(_ reminders: [Reminder], limit: Int) -> [Reminder] {
        Array(reminders.sorted { ($0.date, $0.id) < ($1.date, $1.id) }.prefix(limit))
    }
}
