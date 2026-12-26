public enum Side: Sendable { case mine, theirs }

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

    private func newStatusNames(in project: String) -> [String: String] {
        let changes = statusChanges.filter { $0.project == project }
        return Dictionary(changes.map { ($0.old, currentName(of: $0.old, after: changes)) }) { first, _ in first }
    }

    private func currentName(of name: String, after changes: [StatusChange]) -> String {
        guard let start = changes.lastIndex(where: { $0.old == name }) else { return name }
        return changes[start...].reduce(name) { $1.old == $0 ? $1.new : $0 }
    }
}

extension BoardModel {
    public var isAnswering: Bool { answers > 0 }

    public func isLocked(_ field: TaskField, of key: TaskKey) -> Bool {
        conflicts[key]?.fields.contains(field) == true
    }

    public func resolve(_ key: TaskKey, choosing choices: [TaskField: Side]) async {
        guard choices.keys.contains(where: { isLocked($0, of: key) }), !trashing.contains(key) else { return }
        answers += 1
        defer { answers -= 1 }
        await afterSaves {
            let choices = choices.filter { isLocked($0.key, of: key) }
            guard let conflict = conflicts[key], !choices.isEmpty else { return }
            do {
                let answer = try await disk.write(
                    choices, for: conflict, over: tasks[key] ?? conflict.theirs, newStatusNames: newStatusNames(in: key.project)
                )
                finish(choices, with: answer, for: conflict)
                actionError = nil
            } catch {
                actionError = error.localizedDescription
            }
            await reloadAfterChange()
        }
    }

    func followFiles(in snapshot: BoardSnapshot) {
        for (key, conflict) in conflicts where !isBroken(key) {
            guard var theirs = snapshot.tasks[key] ?? tasks[key] else { continue }
            let project = snapshot.projects.first { $0.id == key.project }
            if project?.status(named: theirs.status) == nil, let name = newStatusNames(in: key.project)[theirs.status],
               project?.status(named: name) != nil {
                theirs.status = name
            }
            let next = conflict.following(theirs)
            if next != conflict { conflicts[key] = next }
        }
    }

    private func finish(_ choices: [TaskField: Side], with answer: AnswerOutcome, for conflict: TaskConflict) {
        let key = conflict.key
        conflicts[key] = conflicts[key]?.answered(Set(choices.keys), with: answer.task)
        drafts[key]?.take(Set(choices.keys), from: answer.task)
        tasks[key] = drafts[key]?.mine ?? answer.task
        if let text = answer.replacedText { keepReplacedText(text, of: conflict) }
    }
}

extension TaskField {
    public var name: String {
        self == .due ? "due date" : rawValue
    }
}

extension TaskConflict {
    public var fieldNames: String {
        let names = fields.map { "the \($0.name)" }
        guard names.count > 1 else { return names.first ?? "" }
        return "\(names.dropLast().joined(separator: ", ")) and \(names[names.count - 1])"
    }

    func following(_ theirs: BoardTask) -> TaskConflict? {
        let mineOnDisk = (try? TaskFile.decode(mineText, id: key.id, defaultStatus: mine.status)) ?? mine
        return with(theirs, fields: fields.filter { field in
            ![mine, mineOnDisk].contains { TaskMerge.same(field, $0, theirs) }
        })
    }

    func answered(_ answered: Set<TaskField>, with task: BoardTask) -> TaskConflict? {
        var theirs = theirs
        for field in answered { TaskMerge.copy(field, from: task, to: &theirs) }
        return with(theirs, fields: fields.filter { !answered.contains($0) })
    }

    private func with(_ theirs: BoardTask, fields: [TaskField]) -> TaskConflict? {
        fields.isEmpty ? nil : TaskConflict(key: key, mine: mine, theirs: theirs, fields: fields, mineText: mineText)
    }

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
