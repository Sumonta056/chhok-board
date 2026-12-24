import Foundation

extension BoardModel {
    public func editProject(_ id: String, _ change: (inout BoardProject) throws -> Void) async throws {
        try await changeDisk {
            var project = try await disk.readProject(id, in: disk.projectFolder(id))
            try change(&project)
            try await disk.save(project)
        }
    }

    public func renameStatus(_ old: String, to new: String, in project: String) async throws {
        try await changeDisk {
            try await disk.renameStatus(old, to: new, in: project)
            replaceStatus(old, with: new.trimmingCharacters(in: BoardStatus.blanks), in: project) {
                try $0.renameStatus(old, to: new)
            }
        }
    }

    public func removeStatus(_ name: String, movingTasksTo other: String, in project: String) async throws {
        try await changeDisk {
            try await disk.removeStatus(name, movingTasksTo: other, in: project)
            replaceStatus(name, with: other, in: project) { try $0.removeStatus(name) }
        }
    }

    public func taskCount(of status: String, in project: String) -> Int {
        guard self.project(project)?.status(named: status) != nil else { return 0 }
        return tasks.count { $0.key.project == project && $0.value.status == status }
    }

    private func changeDisk(_ change: () async throws -> Void) async throws {
        let previous = lastFlush
        let (isBusy, end) = AsyncStream<Never>.makeStream()
        lastFlush = Task { for await _ in isBusy {} }
        defer { end.finish() }
        await previous?.value
        await saveDrafts()
        do {
            try await change()
        } catch {
            await reloadAfterChange()
            throw error
        }
        await reloadAfterChange()
    }

    private func reloadAfterChange() async {
        saveCount += 1
        await reload()
    }

    private func replaceStatus(
        _ old: String, with new: String, in id: String, change: (inout BoardProject) throws -> Void
    ) {
        if let index = projects.firstIndex(where: { $0.id == id }) { try? change(&projects[index]) }
        for key in tasks.keys where key.project == id && tasks[key]?.status == old { tasks[key]?.status = new }
        for key in drafts.keys where key.project == id {
            if drafts[key]?.base.status == old { drafts[key]?.base.status = new }
            if drafts[key]?.mine.status == old { drafts[key]?.mine.status = new }
        }
        if quickAdd?.project == id, quickAdd?.status == old { quickAdd?.status = new }
    }
}
