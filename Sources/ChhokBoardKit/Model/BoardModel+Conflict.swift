struct StatusChange: Sendable {
    let project: String, old: String, new: String
    let isRemoved: Bool
}

extension BoardModel {
    public func isUsed(_ status: String, in project: String) -> Bool {
        taskCount(of: status, in: project) > 0 || hasConflict(about: status, in: project)
    }

    func hasConflict(about status: String, in project: String) -> Bool {
        conflicts.contains { key, conflict in
            key.project == project && conflict.fields.contains(.status)
                && [conflict.mine.status, conflict.theirs.status].contains(status)
        }
    }

    func oldNames(of status: String, in project: String) -> Set<String> {
        let changes = statusChanges.filter { $0.project == project }
        return Set(changes.map(\.old)).filter { $0 != status && currentName(of: $0, after: changes) == status }
    }

    private func currentName(of name: String, after changes: [StatusChange]) -> String {
        guard let start = changes.lastIndex(where: { $0.old == name }) else { return name }
        return changes[start...].reduce(name) { $1.old == $0 ? $1.new : $0 }
    }
}

extension TaskConflict {
    func replacingStatuses(_ changes: some Sequence<StatusChange>) -> TaskConflict? {
        changes.filter { $0.project == key.project }.reduce(self) { $0?.replacingStatus($1) }
    }

    func replacingStatus(_ change: StatusChange, isMineKept: Bool = false) -> TaskConflict? {
        var mine = mine, theirs = theirs
        if !isMineKept, mine.status == change.old { mine.status = change.new }
        if theirs.status == change.old { theirs.status = change.new }
        let fields = fields.filter { $0 != .status || mine.status != theirs.status }
        guard !fields.isEmpty else { return nil }
        return TaskConflict(
            key: key, mine: mine, theirs: theirs, fields: fields,
            mineText: (try? TaskFile.encode(mine, over: mineText)) ?? mineText
        )
    }
}
