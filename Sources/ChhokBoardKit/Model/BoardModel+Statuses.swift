import Foundation

extension BoardModel {
    public func editProject(_ id: String, _ change: (inout BoardProject) throws -> Void) async throws {
        try await changeDisk {
            for _ in 0..<BoardDisk.maximumRounds {
                var (project, text) = try await disk.readProject(id)
                try change(&project)
                if try await disk.save(project, over: text) { return }
            }
            throw DiskError.fileKeepsChanging
        }
    }

    public func editStatus(_ id: StatusID, _ change: (inout BoardProject, String) throws -> Void) async throws {
        try await editProject(id.project) { project in
            let name = try existingName(of: id)
            guard project.status(named: name) != nil else { throw DiskError.unknownStatus(name) }
            try change(&project, name)
        }
    }

    public func renameStatus(_ old: String, to new: String, in project: String) async throws {
        try await changeDisk {
            let move = try await disk.applyRename(of: old, to: new, in: project)
            let change = StatusChange(project: project, old: old, new: new.cleanName, isRemoved: false)
            try finish(change, with: move) { try $0.renameStatus(old, to: new) }
            recordRename(of: old, to: new.cleanName, in: project)
        }
    }

    public func removeStatus(_ name: String, movingTasksTo other: String, in project: String) async throws {
        try await changeDisk {
            let move = try await disk.applyRemove(of: name, movingTasksTo: other, in: project)
            let change = StatusChange(project: project, old: name, new: other, isRemoved: true)
            try finish(change, with: move) { try $0.removeStatus(name) }
        }
    }

    public func removeStatusIfEmpty(_ name: String, in project: String) async throws -> Bool {
        try await changeDisk {
            let isDrafted = drafts.contains { $0.key.project == project && $0.value.mine.status == name }
            if isDrafted || hasConflict(about: name, in: project) {
                var rest = self.project(project)
                try rest?.removeStatus(name)
                return false
            }
            let shown = tasks.filter { $0.key.project == project && $0.value.status == name }.map(\.key.id)
            guard try await disk.removeStatusIfEmpty(name, shownTasks: Set(shown), in: project) else { return false }
            let other = self.project(project)?.statuses.first { $0.name != name }
            let change = StatusChange(project: project, old: name, new: other?.name ?? name, isRemoved: true)
            replaceStatus(change, moved: []) { try $0.removeStatus(name) }
            return true
        }
    }

    public func taskCount(of status: String, in project: String) -> Int {
        guard self.project(project)?.status(named: status) != nil else { return 0 }
        return tasks.count { $0.key.project == project && $0.value.status == status }
    }

    private func changeDisk<Result>(_ change: () async throws -> Result) async throws -> Result {
        projectChanges += 1
        defer { projectChanges -= 1 }
        return try await afterSaves {
            do {
                let result = try await change()
                await reloadAfterChange()
                return result
            } catch {
                await reloadAfterChange()
                throw error
            }
        }
    }

    func afterSaves<Result>(_ work: () async throws -> Result) async rethrows -> Result {
        let previous = lastFlush
        let (isBusy, end) = AsyncStream<Never>.makeStream()
        lastFlush = Task { for await _ in isBusy {} }
        defer { end.finish() }
        await previous?.value
        await saveDrafts()
        return try await work()
    }

    func reloadAfterChange() async {
        saveCount += 1
        await reload()
    }

    private func finish(
        _ change: StatusChange, with move: StatusMove, _ edit: (inout BoardProject) throws -> Void
    ) throws {
        if let error = move.error {
            replaceStatusOfMovedTasks(change, moved: move.tasks)
            throw error
        }
        replaceStatus(change, moved: move.tasks, edit)
        if change.old != change.new { statusChanges.append(change) }
    }

    private func replaceStatusOfMovedTasks(_ change: StatusChange, moved: Set<String>) {
        for key in moved.map({ TaskKey(project: change.project, id: $0) }) {
            if tasks[key]?.status == change.old { tasks[key]?.status = change.new }
            drafts[key]?.replaceStatus(change, isFirst: false, isFileChanged: true)
            skippedDrafts[key]?.replaceStatus(change, isFirst: false, isFileChanged: true)
            conflicts[key] = conflicts[key]?.replacingStatus(change, isMineKept: true)
        }
    }

    private func replaceStatus(
        _ change: StatusChange, moved: Set<String>, _ edit: (inout BoardProject) throws -> Void
    ) {
        let id = change.project, old = change.old, new = change.new
        let isFirst = project(id)?.statuses.first?.name == old
        if let index = projects.firstIndex(where: { $0.id == id }) { try? edit(&projects[index]) }
        for (key, task) in tasks where key.project == id && task.status == old {
            if drafts[key] == nil, skippedDrafts[key] == nil, !moved.contains(key.id) {
                skippedDrafts[key] = TaskDraft(base: task, mine: task)
            }
            tasks[key]?.status = new
        }
        func replace(in drafts: inout [TaskKey: TaskDraft]) {
            for key in drafts.keys where key.project == id {
                drafts[key]?.replaceStatus(change, isFirst: isFirst, isFileChanged: moved.contains(key.id))
            }
        }
        replace(in: &drafts)
        replace(in: &skippedDrafts)
        for (key, conflict) in conflicts where key.project == id { conflicts[key] = conflict.replacingStatus(change) }
        if quickAdd?.project == id, quickAdd?.status == old { quickAdd?.status = new }
    }
}
