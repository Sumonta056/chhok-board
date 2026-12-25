import ChhokBoardKit
import Observation

@Observable
final class WindowState {
    var showsNewProject = false
    var showsProjectSettings = false
    var showsIconPicker = false
    var newStatus: NewStatus?
    var statusRemoval = StatusRemoval()
    let drag = CardDrag()

    func startQuickAdd(in model: BoardModel) {
        if !showsNewProject, !showsProjectSettings, model.startQuickAdd() == .needsProject { showsNewProject = true }
    }
}
