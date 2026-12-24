import Foundation

extension BoardDisk {
    public func save(_ project: BoardProject) throws {
        let file = try projectFile(of: project.id, in: projectFolder(project.id))
        let text = try file.text()
        let old = try ProjectFile.decode(text, id: project.id)

        var project = project
        if project.name != old.name {
            project.name = project.name.singleLine
            guard !project.name.isEmpty else { throw DiskError.emptyProjectName }
        }
        if project.repository != old.repository {
            project.repository = project.repository.flatMap { $0.isEmpty ? nil : $0.homeRelativePath }
        }
        guard project != old else { return }
        try file.replaceText(with: ProjectFile.encode(project, over: text))
    }

    public func renameStatus(_ old: String, to new: String, in project: String) throws {
        let folder = try projectFolder(project)
        var project = try readProject(project, in: folder)
        guard let index = project.statuses.firstIndex(where: { $0.name == old })
        else { throw DiskError.unknownStatus(old) }
        try project.renameStatus(old, to: new)
        let name = project.statuses[index].name
        guard name != old else { return }
        try moveTasks(from: old, to: name, defaultStatus: project.statuses[0].name, in: folder)
        try save(project)
    }

    public func removeStatus(_ name: String, movingTasksTo other: String, in project: String) throws {
        let folder = try projectFolder(project)
        var project = try readProject(project, in: folder)
        guard project.status(named: name) != nil else { throw DiskError.unknownStatus(name) }
        let defaultStatus = project.statuses[0].name
        try project.removeStatus(name)
        guard let other = project.status(named: other) else { throw DiskError.unknownStatus(other) }
        try moveTasks(from: name, to: other.name, defaultStatus: defaultStatus, in: folder)
        try save(project)
    }

    private func moveTasks(from old: String, to new: String, defaultStatus: String, in folder: URL) throws {
        for file in try DiskItem.list(folder) where file.isTaskFile {
            let text: String
            var task: BoardTask
            do {
                text = try file.text()
                task = try TaskFile.decode(text, id: String(file.name.dropLast(3)), defaultStatus: defaultStatus)
            } catch let error where error is FormatError || error is DiskError {
                continue
            }
            guard task.status == old else { continue }
            task.status = new
            try file.replaceText(with: TaskFile.encode(task, over: text))
        }
    }
}

private extension DiskItem {
    func replaceText(with text: String) throws {
        guard FileManager.default.isWritableFile(atPath: url.path) else { throw DiskError.readOnlyFile }
        try Data(text.utf8).write(to: url, options: .atomic)
    }
}
