extension BoardModel {
    public func addProject(named name: String, icon: String, repository: String?) async {
        guard !name.singleLine.cleanName.isEmpty else { return }
        do {
            let project = try await disk.createProject(named: name, icon: icon, repository: repository)
            saveCount += 1
            if !projects.contains(where: { $0.id == project.id }) {
                projects.append(project)
                projects.sortInFinderOrder()
            }
            page = .project(project.id)
            actionError = nil
            if loadError != nil { await reload() }
        } catch {
            actionError = error.localizedDescription
        }
    }
}
