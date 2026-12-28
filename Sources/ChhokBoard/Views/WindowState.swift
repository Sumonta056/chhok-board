import AppKit
import ChhokBoardKit
import Observation

enum BoardLook: CaseIterable {
    case board, calendar
}

@Observable
final class WindowState {
    var look = BoardLook.board
    var showsNewProject = false
    var showsProjectSettings = false
    var showsIconPicker = false
    var newStatus: NewStatus?
    var statusRemoval = StatusRemoval()
    var showsProblems = false
    var comparedTask: TaskKey?
    let drag = CardDrag()
    @ObservationIgnored var openMain: () -> Void = {}

    func show() {
        NSApp.activate()
        openMain()
        NSApp.windows.first { $0.identifier?.rawValue == "main" }?.deminiaturize(nil)
    }

    func startQuickAdd(in model: BoardModel) {
        if comparedTask == nil, !showsNewProject, !showsProjectSettings, model.startQuickAdd() == .needsProject { showsNewProject = true }
    }
}
