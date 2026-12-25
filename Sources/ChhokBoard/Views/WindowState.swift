import ChhokBoardKit
import Observation

@Observable
final class WindowState {
    var showsNewProject = false
    var showsProblems = false
    let drag = CardDrag()

    func startQuickAdd(in model: BoardModel) {
        if !showsNewProject, model.startQuickAdd() == .needsProject { showsNewProject = true }
    }
}
