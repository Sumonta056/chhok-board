import Foundation

public struct QuickAdd: Sendable {
    public let project: String
    public internal(set) var status: String
    public internal(set) var due: Day?
    public var title: String
    public internal(set) var error: String?
    public internal(set) var isSaving = false
    public internal(set) var focusRequest = UUID()
}

public enum QuickAddStart: Sendable {
    case opened, needsProject, notReady
}

extension BoardModel {
    public func startQuickAdd() -> QuickAddStart {
        guard isStarted else { return .notReady }
        if quickAdd?.isSaving == true { return .opened }
        guard let project = openProject ?? projects.first, let status = project.statuses.first else { return .needsProject }
        if page != .project(project.id) { page = .project(project.id) }
        startQuickAdd(to: status.name, in: project.id)
        return .opened
    }

    public func startQuickAdd(to status: String, in project: String, due: Day? = nil) {
        if quickAdd?.isSaving == true { return }
        let title = quickAdd?.project == project ? quickAdd?.title : nil
        quickAdd = QuickAdd(project: project, status: status, due: due, title: title ?? "")
    }

    public func submitQuickAdd() async {
        guard let draft = quickAdd, !draft.isSaving, !draft.title.singleLine.isEmpty else { return }
        quickAdd?.isSaving = true
        await addTask(titled: draft.title, status: draft.status, in: draft.project, due: draft.due)
        guard let error = actionError else {
            quickAdd = nil
            return
        }
        actionError = nil
        quickAdd?.error = error
        quickAdd?.isSaving = false
        quickAdd?.focusRequest = UUID()
    }

    public func closeQuickAdd() {
        if quickAdd?.isSaving != true { quickAdd = nil }
    }

    func moveQuickAddToKnownStatus() {
        guard let draft = quickAdd, let project = project(draft.project), project.status(named: draft.status) == nil,
              let first = project.statuses.first else { return }
        quickAdd?.status = first.name
    }

    private var openProject: BoardProject? {
        guard case .project(let id) = page else { return nil }
        return project(id)
    }
}
