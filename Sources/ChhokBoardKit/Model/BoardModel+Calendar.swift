extension BoardModel {
    public func busyDays(besides key: TaskKey) -> Set<Day> {
        guard let project = project(key.project) else { return [] }
        return Set(tasks.compactMap { other, task in
            guard other.project == key.project, other != key, project.status(named: task.status)?.closed != true else { return nil }
            return task.due?.day
        })
    }
}
