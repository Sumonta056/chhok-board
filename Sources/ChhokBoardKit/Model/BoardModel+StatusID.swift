public struct StatusID: Hashable, Sendable {
    let project: String
    let firstName: String
    let number: Int
}

struct RenamedStatus {
    let id: StatusID
    let name: String
}

extension BoardModel {
    public func statusID(of name: String, in project: String) -> StatusID {
        if let renamed = renamedStatuses.last(where: { $0.id.project == project && $0.name == name }) { return renamed.id }
        let used = renamedStatuses.count { $0.id.project == project && $0.id.firstName == name }
        return StatusID(project: project, firstName: name, number: used)
    }

    public func statusName(of id: StatusID) -> String {
        renamedStatuses.last { $0.id == id }?.name ?? id.firstName
    }

    func recordRename(of old: String, to new: String, in project: String) {
        let id = statusID(of: old, in: project)
        renamedStatuses.removeAll { $0.id == id }
        renamedStatuses.append(RenamedStatus(id: id, name: new))
    }
}
