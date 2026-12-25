import Foundation

extension BoardDisk {
    public func save(_ project: BoardProject) throws {
        let file = try projectFile(of: project.id, in: projectFolder(project.id))
        let text = try file.text()
        let old = try ProjectFile.decode(text, id: project.id)

        var project = project
        if project.name != old.name {
            project.name = project.name.singleLine.cleanName
            guard !project.name.isEmpty else { throw DiskError.emptyProjectName }
        }
        if project.repository != old.repository {
            project.repository = project.repository.flatMap { $0.isEmpty ? nil : $0.homeRelativePath }
        }
        guard project != old else { return }
        try file.replaceText(with: ProjectFile.encode(project, over: text))
    }

    @discardableResult
    public func renameStatus(_ old: String, to new: String, in project: String) throws -> Set<String> {
        let folder = try projectFolder(project)
        let start = try readProject(project, in: folder)
        var changed = start
        try changed.rename(old, to: new)
        guard changed != start, let index = start.statuses.firstIndex(where: { $0.name == old }) else { return [] }
        let name = changed.statuses[index].name
        let moved = try moveTasks(from: old, to: name, defaultStatus: start.statuses[0].name, in: folder)
        try update(project, in: folder) { try $0.rename(old, to: new) }
        return moved
    }

    @discardableResult
    public func removeStatus(_ name: String, movingTasksTo other: String, in project: String) throws -> Set<String> {
        let folder = try projectFolder(project)
        let start = try readProject(project, in: folder)
        var changed = start
        try changed.remove(name, movingTasksTo: other)
        let moved = try moveTasks(from: name, to: other, defaultStatus: start.statuses[0].name, in: folder)
        try update(project, in: folder) { try $0.remove(name, movingTasksTo: other) }
        return moved
    }

    public func removeStatusIfEmpty(
        _ name: String, shownTasks: Set<String> = [], in project: String
    ) throws -> Bool {
        let folder = try projectFolder(project)
        let start = try readProject(project, in: folder)
        var changed = start
        try changed.remove(name)
        var isEmpty = true
        let broken = try readTasks(in: folder, defaultStatus: start.statuses[0].name) { _, _, task in
            if task.status == name { isEmpty = false }
        }
        if !broken.isDisjoint(with: shownTasks) { isEmpty = false }
        guard isEmpty else { return false }
        try update(project, in: folder) { try $0.remove(name) }
        return true
    }

    private func update(_ project: String, in folder: URL, _ change: (inout BoardProject) throws -> Void) throws {
        let file = try projectFile(of: project, in: folder)
        let text = try file.text()
        var project = try ProjectFile.decode(text, id: project)
        try change(&project)
        try file.replaceText(with: ProjectFile.encode(project, over: text))
    }

    private func moveTasks(from old: String, to new: String, defaultStatus: String, in folder: URL) throws -> Set<String> {
        var moved: Set<String> = []
        try readTasks(in: folder, defaultStatus: defaultStatus) { file, text, task in
            guard task.status == old else { return }
            var task = task
            task.status = new
            try file.replaceText(with: TaskFile.encode(task, over: text))
            moved.insert(task.id)
        }
        return moved
    }

    @discardableResult
    private func readTasks(
        in folder: URL, defaultStatus: String, _ action: (DiskItem, String, BoardTask) throws -> Void
    ) throws -> Set<String> {
        var broken: Set<String> = []
        for file in try DiskItem.list(folder) where file.isTaskFile {
            let id = String(file.name.dropLast(3))
            let text: String
            let task: BoardTask
            do {
                text = try file.text()
                task = try TaskFile.decode(text, id: id, defaultStatus: defaultStatus)
            } catch let error where error is FormatError || error is DiskError {
                broken.insert(id)
                continue
            }
            try action(file, text, task)
        }
        return broken
    }
}

private extension BoardProject {
    mutating func rename(_ old: String, to new: String) throws {
        try check(old)
        try renameStatus(old, to: new)
    }

    mutating func remove(_ name: String) throws {
        try check(name)
        try removeStatus(name)
    }

    mutating func remove(_ name: String, movingTasksTo other: String) throws {
        try remove(name)
        try check(other)
    }

    private func check(_ name: String) throws {
        guard status(named: name) != nil else { throw DiskError.unknownStatus(name) }
    }
}

private extension DiskItem {
    func replaceText(with text: String) throws {
        guard FileManager.default.isWritableFile(atPath: url.path) else { throw DiskError.readOnlyFile }
        try Data(text.utf8).write(to: url, options: .atomic)
    }
}
