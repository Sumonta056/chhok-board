import Foundation

extension BoardModel {
    public func isMovingToTrash(_ key: TaskKey) -> Bool {
        trashing.contains(key)
    }

    public var hasUnfinishedWork: Bool {
        hasUnsavedEdits || !trashWork.isEmpty || isChangingProject || isAnswering || !unkeptVersions.isEmpty
    }

    public var isChangingProject: Bool { projectChanges > 0 }

    public var isMovingTask: Bool { trashWork.count > attachmentWork.count }

    public func finishWork() async {
        await finishSaves()
        guard !unkeptVersions.isEmpty else { return }
        await finishHistory()
        await finishSaves()
    }

    private func finishSaves() async {
        repeat {
            while let work = trashWork.values.first { await work.value }
            await flush()
        } while !trashWork.isEmpty || isChangingProject || isAnswering
    }

    public func trash(_ key: TaskKey) async {
        guard let task = tasks[key], trashing.insert(key).inserted else { return }
        let files = attachments[key]
        await run { await self.moveToTrash(key, shownAs: task, with: files) }
    }

    func run(onAttachment: Bool = false, _ work: @escaping @MainActor () async -> Void) async {
        let id = UUID()
        let task = Task {
            await work()
            trashWork[id] = nil
            attachmentWork.remove(id)
        }
        trashWork[id] = task
        if onAttachment { attachmentWork.insert(id) }
        await task.value
    }

    private func moveToTrash(_ key: TaskKey, shownAs first: BoardTask, with firstFiles: [Attachment]?) async {
        await flush()
        guard saveErrors[key] == nil else {
            trashing.remove(key)
            show("The task was not moved to the Trash, because its last changes are not saved", about: key)
            return
        }
        let task = tasks[key] ?? first, files = tasks[key] == nil ? firstFiles : attachments[key]
        do {
            let trashed = try await disk.trash(key)
            saveCount += 1
            let removed = RemovedTask(
                trashed: trashed, task: tasks[key] ?? task, attachments: files, conflict: conflicts[key], draft: drafts[key],
                skippedDraft: skippedDrafts[key], statusChangeCount: statusChanges.count
            )
            forget(key)
            dropMessages(about: key)
            guard !trashed.moved.isEmpty else {
                show("The file of the task was already removed", about: key)
                return
            }
            show("Task moved to the Trash", about: key) { [weak self] in await self?.undo(removed) }
        } catch {
            await reload()
            trashing.remove(key)
            if tasks[key] == nil, !isBroken(key) { forget(key) }
            show("The task could not be moved to the Trash. \(error.localizedDescription)", about: key)
        }
    }

    private func forget(_ key: TaskKey) {
        trashing.remove(key)
        drafts[key] = nil
        skippedDrafts[key] = nil
        saveErrors[key] = nil
        brokenTasks[key] = nil
        tasks[key] = nil
        attachments[key] = nil
        conflicts[key] = nil
        if openTask == key { openTask = nil }
        updateTagFilter()
    }

    private func undo(_ removed: RemovedTask) async {
        guard !removed.isUsed else { return }
        removed.isUsed = true
        await run { await self.restore(removed) }
    }

    private func restore(_ removed: RemovedTask) async {
        let key = removed.trashed.key
        do {
            try await disk.restore(removed.trashed)
        } catch {
            let isInTrash = await disk.isInTrash(removed.trashed)
            show("The task could not be restored. It is \(isInTrash ? "" : "not ")in the Trash.", about: key)
            return
        }
        saveCount += 1
        dropMessages(about: key)
        showAgain(removed)
        skippedDrafts[key] = removed.skippedDraft ?? removed.draft
        if conflicts[key] == nil {
            conflicts[key] = removed.conflict?.replacingStatuses(statusChanges.dropFirst(removed.statusChangeCount))
        }
        await reload()
        if project(key.project) != nil, isBroken(key) { showAgain(removed) }
        open(key)
        if project(key.project) == nil || isBroken(key.project) {
            show("The file of the task is back, but the Project cannot be read.", about: key)
        } else if tasks[key] == nil {
            show("The file of the task is back, but the Task cannot be read.", about: key)
        }
    }

    private func showAgain(_ removed: RemovedTask) {
        let key = removed.trashed.key
        guard tasks[key] == nil else { return }
        tasks[key] = removed.task
        attachments[key] = removed.attachments
    }

    private func open(_ key: TaskKey) {
        guard let task = tasks[key] else { return }
        if !filter.matches(task) { filter = BoardFilter() }
        let isListed = page == .all && sections().contains { section in
            section.id == key.project && section.tasks.contains { $0.id == key.id }
        }
        if !isListed, page != .project(key.project) { page = .project(key.project) }
        openTask = key
    }

    func show(_ text: String, about key: TaskKey, undo: (@MainActor @Sendable () async -> Void)? = nil) {
        notice = Notice(text: text, task: key, undo: undo)
    }
}

@MainActor
private final class RemovedTask {
    let trashed: TrashedTask
    let task: BoardTask
    let attachments: [Attachment]?
    let conflict: TaskConflict?
    let draft: TaskDraft?
    let skippedDraft: TaskDraft?
    let statusChangeCount: Int
    var isUsed = false

    init(
        trashed: TrashedTask, task: BoardTask, attachments: [Attachment]?, conflict: TaskConflict?, draft: TaskDraft?,
        skippedDraft: TaskDraft?, statusChangeCount: Int
    ) {
        self.trashed = trashed
        self.task = task
        self.attachments = attachments
        self.conflict = conflict
        self.draft = draft
        self.skippedDraft = skippedDraft
        self.statusChangeCount = statusChangeCount
    }
}
