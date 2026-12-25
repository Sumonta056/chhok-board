import Foundation

extension BoardModel {
    public func editProject(_ id: String, _ change: (inout BoardProject) throws -> Void) async throws {
        try await changeDisk {
            var project = try await disk.readProject(id, in: disk.projectFolder(id))
            try change(&project)
            try await disk.save(project)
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
            let moved = try await disk.renameStatus(old, to: new, in: project)
            recordRename(of: old, to: new.cleanName, in: project)
            replaceStatus(old, with: new.cleanName, in: project, isRemoved: false, moved: moved) {
                try $0.renameStatus(old, to: new)
            }
        }
    }

    public func removeStatus(_ name: String, movingTasksTo other: String, in project: String) async throws {
        try await changeDisk {
            let moved = try await disk.removeStatus(name, movingTasksTo: other, in: project)
            replaceStatus(name, with: other, in: project, isRemoved: true, moved: moved) { try $0.removeStatus(name) }
        }
    }

    public func removeStatusIfEmpty(_ name: String, in project: String) async throws -> Bool {
        try await changeDisk {
            if drafts.contains(where: { $0.key.project == project && $0.value.mine.status == name }) {
                var rest = self.project(project)
                try rest?.removeStatus(name)
                return false
            }
            let shown = tasks.filter { $0.key.project == project && $0.value.status == name }.map(\.key.id)
            guard try await disk.removeStatusIfEmpty(name, shownTasks: Set(shown), in: project) else { return false }
            let other = self.project(project)?.statuses.first { $0.name != name }
            replaceStatus(name, with: other?.name ?? name, in: project, isRemoved: true, moved: []) {
                try $0.removeStatus(name)
            }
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
        let previous = lastFlush
        let (isBusy, end) = AsyncStream<Never>.makeStream()
        lastFlush = Task { for await _ in isBusy {} }
        defer { end.finish() }
        await previous?.value
        await saveDrafts()
        do {
            let result = try await change()
            await reloadAfterChange()
            return result
        } catch {
            await reloadAfterChange()
            throw error
        }
    }

    private func reloadAfterChange() async {
        saveCount += 1
        await reload()
    }

    private func replaceStatus(
        _ old: String, with new: String, in id: String, isRemoved: Bool, moved: Set<String>,
        change: (inout BoardProject) throws -> Void
    ) {
        if let index = projects.firstIndex(where: { $0.id == id }) { try? change(&projects[index]) }
        for (key, task) in tasks where key.project == id && task.status == old {
            if drafts[key] == nil, skippedDrafts[key] == nil, !moved.contains(key.id) {
                skippedDrafts[key] = TaskDraft(base: task, mine: task)
            }
            tasks[key]?.status = new
        }
        func replace(in drafts: inout [TaskKey: TaskDraft]) {
            for key in drafts.keys where key.project == id {
                drafts[key]?.replaceStatus(
                    old, with: new, isRemoved: isRemoved, isFileChanged: moved.contains(key.id)
                )
            }
        }
        replace(in: &drafts)
        replace(in: &skippedDrafts)
        if quickAdd?.project == id, quickAdd?.status == old { quickAdd?.status = new }
    }
}
