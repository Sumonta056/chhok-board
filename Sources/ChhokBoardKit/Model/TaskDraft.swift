struct TaskDraft: Sendable {
    let base: BoardTask
    private(set) var mine: BoardTask
    private(set) var isMoved: Bool
    private(set) var fileStatus: String?
    private var oldFileStatuses: Set<String> = []
    private var oldNamesOfMine: Set<String> = []

    init(base: BoardTask, mine: BoardTask) {
        self.base = base
        self.mine = mine
        isMoved = mine.status != base.status
        fileStatus = base.status
    }

    var changesOnlyOrder: Bool { changes(in: mine).isSubset(of: [.order]) }

    func changes(in mine: BoardTask) -> Set<TaskField> {
        let others = TaskMerge.changes(from: base, to: mine).subtracting([.status])
        return isMoved ? others.union([.status]) : others
    }

    func isUnchanged(_ status: String, in statuses: [String]) -> Bool {
        if status == fileStatus { return true }
        return !statuses.contains(status) && (oldFileStatuses.contains(status) || oldNamesOfMine.contains(status))
    }

    mutating func edit(_ task: BoardTask) {
        if task.status != mine.status {
            isMoved = task.status != fileStatus
            oldNamesOfMine = []
        }
        mine = task
    }

    mutating func replaceStatus(_ old: String, with new: String, isRemoved: Bool, isFileChanged: Bool) {
        if fileStatus == old {
            fileStatus = isRemoved && !isFileChanged ? nil : new
            if isFileChanged { oldFileStatuses = [] } else { oldFileStatuses.insert(old) }
        }
        if mine.status == old {
            mine.status = new
            if isFileChanged { oldNamesOfMine = [] } else { oldNamesOfMine.insert(old) }
        }
    }

    func applied(to file: BoardTask, in statuses: [String]) -> TaskDraft? {
        guard file.status != mine.status, statuses.contains(mine.status), isUnchanged(file.status, in: statuses) else { return nil }
        var task = file
        task.status = mine.status
        var next = TaskDraft(base: file, mine: task)
        next.copyStatusState(from: self)
        return next
    }

    private mutating func copyStatusState(from draft: TaskDraft) {
        isMoved = draft.isMoved
        fileStatus = draft.fileStatus
        oldFileStatuses = draft.oldFileStatuses
        oldNamesOfMine = draft.oldNamesOfMine
    }

    func rebased(after sent: BoardTask, outcome: DraftOutcome) -> TaskDraft {
        let saved = outcome.saved.task
        let clean = sent.cleaned
        var newBase = saved
        var newMine = saved
        let kept = TaskField.allCases.filter {
            !TaskMerge.same($0, mine, sent) || outcome.saved.conflict?.fields.contains($0) == true
        }
        for field in kept {
            TaskMerge.copy(field, from: mine, to: &newMine)
            if !TaskMerge.same(field, clean, saved) { TaskMerge.copy(field, from: base, to: &newBase) }
        }
        var next = TaskDraft(base: newBase, mine: newMine)
        if kept.contains(.status), outcome.hasStatusOfAgent { next.copyStatusState(from: self) }
        return next
    }
}

private extension BoardTask {
    var cleaned: BoardTask {
        let text = try? TaskFile.encode(self, over: nil)
        return text.flatMap { try? TaskFile.decode($0, id: id, defaultStatus: status) } ?? self
    }
}
