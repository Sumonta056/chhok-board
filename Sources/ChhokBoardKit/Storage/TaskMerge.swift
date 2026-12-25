public enum TaskField: String, CaseIterable, Sendable {
    case title, status, priority, tags, due, order, checklist, description
}

public struct MergeResult: Equatable, Sendable {
    public let merged: BoardTask
    public let conflicts: [TaskField]
}

public enum TaskMerge {
    public static func merge(base: BoardTask, mine: BoardTask, theirs: BoardTask) -> MergeResult {
        merge(mine, changes(from: base, to: mine), with: theirs, changes(from: base, to: theirs))
    }

    static func changes(from base: BoardTask, to task: BoardTask) -> Set<TaskField> {
        Set(TaskField.allCases.filter { !same($0, base, task) })
    }

    static func merge(
        _ mine: BoardTask, _ myChanges: Set<TaskField>, with theirs: BoardTask, _ theirChanges: Set<TaskField>
    ) -> MergeResult {
        var merged = theirs
        var conflicts: [TaskField] = []
        for field in TaskField.allCases where myChanges.contains(field) {
            if field == .order || !theirChanges.contains(field) {
                copy(field, from: mine, to: &merged)
            } else if !same(field, mine, theirs) {
                conflicts.append(field)
            }
        }
        return MergeResult(merged: merged, conflicts: conflicts)
    }

    public static func copy(_ field: TaskField, from source: BoardTask, to target: inout BoardTask) {
        switch field {
        case .title: target.title = source.title
        case .status: target.status = source.status
        case .priority: target.priority = source.priority
        case .tags: target.tags = source.tags
        case .due: target.due = source.due
        case .order: target.order = source.order
        case .checklist: target.checklist = source.checklist
        case .description: target.description = source.description
        }
    }

    static func same(_ field: TaskField, _ first: BoardTask, _ second: BoardTask) -> Bool {
        switch field {
        case .title: first.title == second.title
        case .status: first.status == second.status
        case .priority: first.priority == second.priority
        case .tags: first.tags == second.tags
        case .due: first.due == second.due
        case .order: first.order == second.order
        case .checklist: first.checklist == second.checklist
        case .description: first.description == second.description
        }
    }
}
