import ChhokBoardKit
import SwiftUI

struct QuickAdd {
    let project: String
    let status: String
    var title = ""
    var error: String?
    var isSaving = false
    var focusRequest = UUID()
}

@Observable
final class WindowState {
    var showsNewProject = false
    var quickAdd: QuickAdd?

    func startQuickAdd(in model: BoardModel) {
        guard !showsNewProject else { return }
        guard let project = model.openProject ?? model.projects.first, let status = project.statuses.first else {
            showsNewProject = true
            return
        }
        if model.openProject == nil { model.page = .project(project.id) }
        startQuickAdd(to: status.name, in: project.id)
    }

    func startQuickAdd(to status: String, in project: String) {
        if quickAdd?.isSaving == true { return }
        let title = quickAdd?.project == project ? quickAdd?.title : nil
        quickAdd = QuickAdd(project: project, status: status, title: title ?? "")
    }

    func submitQuickAdd(to model: BoardModel) async {
        guard let draft = quickAdd, !draft.isSaving, !draft.title.singleLine.isEmpty else { return }
        quickAdd?.isSaving = true
        await model.addTask(titled: draft.title, status: draft.status, in: draft.project)
        guard let error = model.actionError else {
            quickAdd = nil
            return
        }
        model.actionError = nil
        quickAdd?.error = error
        quickAdd?.isSaving = false
        quickAdd?.focusRequest = UUID()
        AccessibilityNotification.Announcement(error).post()
    }

    func closeQuickAdd() {
        if quickAdd?.isSaving != true { quickAdd = nil }
    }
}
