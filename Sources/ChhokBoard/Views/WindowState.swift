import ChhokBoardKit
import Observation

@Observable
final class WindowState {
    var showsNewProject = false

    func startQuickAdd(in model: BoardModel) {
        if !showsNewProject, model.startQuickAdd() == .needsProject { showsNewProject = true }
    }
}
