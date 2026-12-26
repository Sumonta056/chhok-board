extension BoardModel {
    public enum Direction: Sendable {
        case up, down, left, right
    }

    public func move(_ key: TaskKey, to status: String, before next: String?) {
        guard !trashing.contains(key), let task = tasks[key],
              let project = project(key.project), project.status(named: status) != nil else { return }
        if task.status != status, isLocked(.status, of: key) { return }
        if task.status == status, isAtVisiblePosition(key, in: status, before: next) { return }
        let column = cards(in: status, of: key.project)
        let unknown = Set(column.filter { $0.id != key.id && project.status(named: $0.status) == nil }.map(\.id))
        var orders = BoardOrder.place(key.id, before: next, in: column, fixed: unknown)
        let order = orders.removeValue(forKey: key.id) ?? task.order
        edit(key) {
            $0.status = status
            $0.order = order
        }
        for (id, order) in orders {
            edit(TaskKey(project: key.project, id: id)) { $0.order = order }
        }
    }

    public func nudge(_ key: TaskKey, _ direction: Direction) {
        let columns = columns(of: key.project)
        for (position, column) in columns.enumerated() {
            guard let index = column.tasks.firstIndex(where: { $0.id == key.id }) else { continue }
            let step = direction == .up || direction == .left ? -1 : 1
            switch direction {
            case .up, .down:
                guard column.tasks.indices.contains(index + step) else { return }
                let next = direction == .up ? index - 1 : index + 2
                move(key, to: column.status.name, before: column.tasks.dropFirst(next).first?.id)
            case .left, .right:
                guard columns.indices.contains(position + step) else { return }
                move(key, to: columns[position + step].status.name, before: nil)
            }
            return
        }
    }

    private func isAtVisiblePosition(_ key: TaskKey, in status: String, before next: String?) -> Bool {
        let visible = columns(of: key.project).first { $0.status.name == status }?.tasks.map(\.id) ?? []
        guard let index = visible.firstIndex(of: key.id) else { return false }
        return next == key.id || next == visible.dropFirst(index + 1).first
    }
}
