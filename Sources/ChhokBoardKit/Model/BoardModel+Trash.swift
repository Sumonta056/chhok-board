import Foundation

extension BoardModel {
    public func isMovingToTrash(_ key: TaskKey) -> Bool {
        trashing.contains(key)
    }

    public var hasUnfinishedWork: Bool { hasUnsavedEdits || !trashWork.isEmpty }

    public func finishWork() async {
        repeat {
            while let work = trashWork.values.first { await work.value }
            await flush()
        } while !trashWork.isEmpty
    }

    public func trash(_ key: TaskKey) async {
        guard tasks[key] != nil, trashing.insert(key).inserted else { return }
        await run { await self.moveToTrash(key) }
    }

    private func run(_ work: @escaping @MainActor () async -> Void) async {
        let id = UUID()
        let task = Task {
            await work()
            trashWork[id] = nil
        }
        trashWork[id] = task
        await task.value
    }

    private func moveToTrash(_ key: TaskKey) async {
        await flush()
        guard saveErrors[key] == nil else {
            trashing.remove(key)
            show("The task was not moved to the Trash, because its last changes are not saved")
            return
        }
        let task = tasks[key], files = attachments[key]
        do {
            let trashed = try await disk.trash(key)
            saveCount += 1
            let removed = RemovedTask(
                trashed: trashed, task: task, attachments: files, conflict: conflicts[key], draft: drafts[key]
            )
            forget(key)
            guard !trashed.moved.isEmpty else {
                show("The file of the task was already removed")
                return
            }
            show("Task moved to the Trash") { [weak self] in await self?.undo(removed) }
        } catch {
            await reload()
            trashing.remove(key)
            if tasks[key] == nil, openTask == key { openTask = nil }
            show("The task could not be moved to the Trash. \(error.localizedDescription)")
        }
    }

    private func forget(_ key: TaskKey) {
        trashing.remove(key)
        drafts[key] = nil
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
            show("The task could not be restored. It is \(isInTrash ? "" : "not ")in the Trash.")
            return
        }
        saveCount += 1
        showAgain(removed)
        if conflicts[key] == nil { conflicts[key] = removed.conflict }
        await reload()
        if project(key.project) != nil, isBroken(key) { showAgain(removed) }
        if let draft = removed.draft { edit(key) { $0.order = draft.mine.order } }
        open(key)
        if project(key.project) == nil || isBroken(key.project) {
            show("The file of the task is back, but the Project cannot be read.")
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

    private func show(_ text: String, undo: (@MainActor @Sendable () async -> Void)? = nil) {
        notice = Notice(text: text, undo: undo)
    }
}

@MainActor
private final class RemovedTask {
    let trashed: TrashedTask
    let task: BoardTask?
    let attachments: [Attachment]?
    let conflict: TaskConflict?
    let draft: TaskDraft?
    var isUsed = false

    init(
        trashed: TrashedTask, task: BoardTask?, attachments: [Attachment]?, conflict: TaskConflict?, draft: TaskDraft?
    ) {
        self.trashed = trashed
        self.task = task
        self.attachments = attachments
        self.conflict = conflict
        self.draft = draft
    }
}
