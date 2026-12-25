import AppKit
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
    let drag = CardDrag()
    @ObservationIgnored var openMain: () -> Void = {}

    func show() {
        NSApp.activate()
        openMain()
        NSApp.windows.first { $0.identifier?.rawValue == "main" }?.deminiaturize(nil)
    }

    func startQuickAdd(in model: BoardModel) {
        if !showsNewProject, !showsProjectSettings, model.startQuickAdd() == .needsProject { showsNewProject = true }
    }
}
