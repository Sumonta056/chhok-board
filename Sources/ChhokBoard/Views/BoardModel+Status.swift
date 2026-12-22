import ChhokBoardKit

extension BoardModel {
    func project(_ id: String) -> BoardProject? {
        projects.first { $0.id == id }
    }

    var openProject: BoardProject? {
        guard case .project(let id) = page else { return nil }
        return project(id)
    }

    func isClosed(_ key: TaskKey) -> Bool {
        guard let project = project(key.project), let task = tasks[key] else { return false }
        return (project.status(named: task.status) ?? project.statuses.first)?.closed ?? false
    }
}
