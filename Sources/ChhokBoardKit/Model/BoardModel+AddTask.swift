extension BoardModel {
    public func addTask(titled title: String, status: String, in project: String) async {
        guard !title.singleLine.isEmpty else { return }
        let startPage = page
        do {
            let order = firstOrder(in: status, of: project)
            let task = try await disk.createTask(titled: title, status: status, order: order, in: project)
            let key = TaskKey(project: project, id: task.id)
            tasks[key] = task
            let isShown = page == .all || page == .project(project)
            if isShown || page == startPage { openTask = key }
            if isShown, !filter.matches(task) { filter = BoardFilter() }
            actionError = nil
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func firstOrder(in status: String, of id: String) -> Double? {
        guard let project = project(id) else { return nil }
        let column = tasks
            .filter { $0.key.project == id && (project.status(named: $0.value.status) ?? project.statuses[0]).name == status }
            .map(\.value)
        let first = BoardOrder.sorted(column).first
        let order = BoardOrder.place("", before: first?.id, in: column)[""]
        guard let lowest = first?.order, order.map({ $0 >= lowest }) ?? true else { return order }
        return max(lowest.nextDown, -.greatestFiniteMagnitude)
    }
}
