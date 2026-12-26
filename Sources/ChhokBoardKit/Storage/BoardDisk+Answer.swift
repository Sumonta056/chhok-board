struct AnswerOutcome: Sendable {
    let task: BoardTask
    let replacedText: String?
}

extension BoardDisk {
    func write(
        _ choices: [TaskField: Side], for conflict: TaskConflict, over newest: BoardTask, newStatusNames: [String: String]
    ) throws -> AnswerOutcome {
        let key = conflict.key
        let folder = try projectFolder(key.project)
        let mine = choices.filter { $0.value == .mine }.keys
        return try rewrite(
            find: { try taskFile(key.id, in: folder) }, creating: folder.appending(component: "\(key.id).md")
        ) { text in
            let statuses = try? readProject(key.project, in: folder).statuses.map(\.name)
            let defaultStatus = statuses?.first ?? newest.status
            let onDisk = try text.map { try TaskFile.decode($0, id: key.id, defaultStatus: defaultStatus) }
            var task = onDisk ?? newest
            if choices[.status] == .theirs, statuses?.contains(task.status) == false, let name = newStatusNames[task.status],
               statuses?.contains(name) == true {
                task.status = name
            }
            for field in mine { TaskMerge.copy(field, from: conflict.mine, to: &task) }
            if mine.contains(.status), statuses?.contains(task.status) != true { throw DiskError.unknownStatus(task.status) }
            if let onDisk, onDisk == task { return (nil, AnswerOutcome(task: onDisk, replacedText: nil)) }
            let newText = try TaskFile.encode(task, over: text ?? conflict.mineText)
            let saved = try TaskFile.decode(newText, id: key.id, defaultStatus: defaultStatus)
            return (newText, AnswerOutcome(task: saved, replacedText: mine.isEmpty ? nil : text))
        }
    }
}
