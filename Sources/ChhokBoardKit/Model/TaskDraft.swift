struct TaskDraft: Sendable {
    private(set) var base: BoardTask
    private(set) var mine: BoardTask
    private(set) var isMoved: Bool
    private(set) var fileStatus: String?
    private var oldFileStatuses: Set<String> = []
    private var oldNamesOfMine: Set<String> = []
    private var isMissingStatusReplaced = false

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

    func fillsMissingStatus(hasStatus: Bool) -> Bool { !hasStatus && isMissingStatusReplaced }

    func isUnchanged(_ status: String, hasStatus: Bool, in statuses: [String]) -> Bool {
        if status == fileStatus || fillsMissingStatus(hasStatus: hasStatus) { return true }
        return !statuses.contains(status) && (oldFileStatuses.contains(status) || oldNamesOfMine.contains(status))
    }

    mutating func edit(_ task: BoardTask, oldNamesOfStatus: Set<String>) {
        if task.status != mine.status {
            isMoved = task.status != fileStatus
            oldNamesOfMine = oldNamesOfStatus
        }
        mine = task
    }

    mutating func take(_ fields: Set<TaskField>, from file: BoardTask) {
        for field in fields {
            TaskMerge.copy(field, from: file, to: &base)
            TaskMerge.copy(field, from: file, to: &mine)
        }
        guard fields.contains(.status) else { return }
        isMoved = false
        fileStatus = file.status
        oldFileStatuses = []
        oldNamesOfMine = []
        isMissingStatusReplaced = false
    }

    mutating func replaceStatus(_ change: StatusChange, isFirst: Bool, isFileChanged: Bool) {
        let old = change.old, new = change.new, isRemoved = change.isRemoved
        if isFileChanged { isMissingStatusReplaced = false } else if isRemoved, isFirst { isMissingStatusReplaced = true }
        if fileStatus == old {
            fileStatus = isRemoved && !isFileChanged ? nil : new
            if isFileChanged { oldFileStatuses = [] } else { oldFileStatuses.insert(old) }
        }
        if mine.status == old {
            mine.status = new
            if isFileChanged { oldNamesOfMine = [] } else { oldNamesOfMine.insert(old) }
        }
    }

    func applied(to file: BoardTask, hasStatus: Bool, in statuses: [String]) -> TaskDraft? {
        let changesStatus = (file.status != mine.status || fillsMissingStatus(hasStatus: hasStatus))
            && statuses.contains(mine.status) && isUnchanged(file.status, hasStatus: hasStatus, in: statuses)
        var task = file
        if changesStatus { task.status = mine.status }
        if mine.order != base.order { task.order = mine.order }
        guard changesStatus || task != file else { return nil }
        var next = TaskDraft(base: file, mine: task)
        if changesStatus { next.copyStatusState(from: self) }
        return next
    }

    private mutating func copyStatusState(from draft: TaskDraft) {
        isMoved = draft.isMoved
        fileStatus = draft.fileStatus
        oldFileStatuses = draft.oldFileStatuses
        oldNamesOfMine = draft.oldNamesOfMine
        isMissingStatusReplaced = draft.isMissingStatusReplaced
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
