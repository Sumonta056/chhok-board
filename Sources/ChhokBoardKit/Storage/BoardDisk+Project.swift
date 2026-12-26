import Foundation

extension BoardDisk {
    public func save(_ project: BoardProject) throws {
        let (_, text) = try readProject(project.id)
        guard try save(project, over: text) else { throw DiskError.fileKeepsChanging }
    }

    func readProject(_ id: String) throws -> (project: BoardProject, text: String) {
        let text = try projectFile(of: id, in: projectFolder(id)).text()
        return (try ProjectFile.decode(text, id: id), text)
    }

    func save(_ project: BoardProject, over start: String) throws -> Bool {
        try rewriteProject(project.id, in: projectFolder(project.id)) { text in
            guard text.hasSameBytes(as: start) else { return (nil, false) }
            let old = try ProjectFile.decode(text, id: project.id)
            var project = project
            if project.name != old.name {
                project.name = project.name.singleLine.cleanName
                guard !project.name.isEmpty else { throw DiskError.emptyProjectName }
            }
            if project.repository != old.repository {
                project.repository = project.repository.flatMap { $0.isEmpty ? nil : $0.homeRelativePath }
            }
            guard project != old else { return (nil, true) }
            return (try ProjectFile.encode(project, over: text), true)
        }
    }

    @discardableResult
    public func renameStatus(_ old: String, to new: String, in project: String) throws -> Set<String> {
        try applyRename(of: old, to: new, in: project).finished()
    }

    @discardableResult
    public func removeStatus(_ name: String, movingTasksTo other: String, in project: String) throws -> Set<String> {
        try applyRemove(of: name, movingTasksTo: other, in: project).finished()
    }

    func applyRename(of old: String, to new: String, in project: String) throws -> StatusMove {
        let folder = try projectFolder(project)
        let start = try readProject(project, in: folder)
        var changed = start
        try changed.rename(old, to: new)
        guard changed != start, let index = start.statuses.firstIndex(where: { $0.name == old })
        else { return StatusMove() }
        return moveTasks(from: old, to: changed.statuses[index].name, of: start, in: folder) {
            try $0.rename(old, to: new)
        }
    }

    func applyRemove(of name: String, movingTasksTo other: String, in project: String) throws -> StatusMove {
        let folder = try projectFolder(project)
        let start = try readProject(project, in: folder)
        var changed = start
        try changed.remove(name, movingTasksTo: other)
        return moveTasks(from: name, to: other, of: start, in: folder) { try $0.remove(name, movingTasksTo: other) }
    }

    public func removeStatusIfEmpty(
        _ name: String, shownTasks: Set<String> = [], in project: String
    ) throws -> Bool {
        let folder = try projectFolder(project)
        let start = try readProject(project, in: folder)
        var changed = start
        try changed.remove(name)
        var isEmpty = true
        let broken = try readTasks(in: folder, defaultStatus: start.statuses[0].name) { _, task in
            if task.status == name { isEmpty = false }
        }
        if !broken.isDisjoint(with: shownTasks) { isEmpty = false }
        guard isEmpty else { return false }
        try update(project, in: folder) { try $0.remove(name) }
        return true
    }

    private func update(_ project: String, in folder: URL, _ change: (inout BoardProject) throws -> Void) throws {
        try rewriteProject(project, in: folder) { text in
            var project = try ProjectFile.decode(text, id: project)
            try change(&project)
            return (try ProjectFile.encode(project, over: text), ())
        }
    }

    private func rewriteProject<Result>(
        _ project: String, in folder: URL, _ change: (String) throws -> (text: String?, result: Result)
    ) throws -> Result {
        try rewrite(
            find: { try projectFile(of: project, in: folder) }, creating: folder.appending(component: "project.md")
        ) { text in
            guard let text else { throw DiskError.missingProjectFile(project) }
            return try change(text)
        }
    }

    private func moveTasks(
        from old: String, to new: String, of project: BoardProject, in folder: URL,
        then change: (inout BoardProject) throws -> Void
    ) -> StatusMove {
        var move = StatusMove()
        let defaultStatus = project.statuses[0].name
        do {
            try readTasks(in: folder, defaultStatus: defaultStatus) { file, task in
                guard task.status == old else { return }
                let url = folder.appending(component: file.name)
                let isMoved = try rewrite(
                    find: { try DiskItem.item(named: file.name, at: URL(filePath: url.path)) }, creating: url
                ) { text in
                    guard let text else { return (nil, false) }
                    var task = try TaskFile.decode(text, id: task.id, defaultStatus: defaultStatus)
                    guard task.status == old else { return (nil, false) }
                    task.status = new
                    return (try TaskFile.encode(task, over: text), true)
                }
                if isMoved { move.tasks.insert(task.id) }
            }
            try update(project.id, in: folder, change)
        } catch {
            move.error = error
        }
        return move
    }

    @discardableResult
    private func readTasks(
        in folder: URL, defaultStatus: String, _ action: (DiskItem, BoardTask) throws -> Void
    ) throws -> Set<String> {
        var broken: Set<String> = []
        for file in try DiskItem.list(folder) where file.isTaskFile {
            let id = String(file.name.dropLast(3))
            do {
                try action(file, TaskFile.decode(file.text(), id: id, defaultStatus: defaultStatus))
            } catch is FormatError {
                broken.insert(id)
            } catch DiskError.linkedFile, DiskError.notUTF8 {
                broken.insert(id)
            }
        }
        return broken
    }
}

struct StatusMove: Sendable {
    var tasks: Set<String> = []
    var error: (any Error)?

    func finished() throws -> Set<String> {
        if let error { throw error }
        return tasks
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
