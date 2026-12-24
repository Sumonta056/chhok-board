extension BoardModel {
    public func move(_ key: TaskKey, to status: String, before next: String?) {
        guard let task = tasks[key], project(key.project)?.status(named: status) != nil else { return }
        if task.status == status, isAtVisiblePosition(key, in: status, before: next) { return }
        var orders = BoardOrder.place(key.id, before: next, in: cards(in: status, of: key.project))
        let order = orders.removeValue(forKey: key.id) ?? task.order
        edit(key) {
            $0.status = status
            $0.order = order
        }
        for (id, order) in orders {
            edit(TaskKey(project: key.project, id: id)) { $0.order = order }
        }
    }

    private func isAtVisiblePosition(_ key: TaskKey, in status: String, before next: String?) -> Bool {
        let visible = columns(of: key.project).first { $0.status.name == status }?.tasks.map(\.id) ?? []
        guard let index = visible.firstIndex(of: key.id) else { return false }
        return next == key.id || next == visible.dropFirst(index + 1).first
    }
}
