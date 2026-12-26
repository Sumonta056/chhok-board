import ChhokBoardKit
import Observation

@Observable
final class WindowState {
    var showsNewProject = false
    var showsProjectSettings = false
    var showsIconPicker = false
    var newStatus: NewStatus?
    var statusRemoval = StatusRemoval()
    var showsProblems = false
    var comparedTask: TaskKey?
    let drag = CardDrag()

    func startQuickAdd(in model: BoardModel) {
        if comparedTask == nil, !showsNewProject, !showsProjectSettings, model.startQuickAdd() == .needsProject { showsNewProject = true }
    }
}
