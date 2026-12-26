import ChhokBoardKit
import SwiftUI

struct ProjectCommands: Commands {
    let window: WindowState
    let model: BoardModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) { ProjectCommandItems(window: window, model: model) }
    }
}

struct ProjectCommandItems: View {
    let window: WindowState
    let model: BoardModel

    var body: some View {
        Group {
            Button("New Task") { window.startQuickAdd(in: model) }
                .keyboardShortcut("n")
            Button("New Project…") { window.showsNewProject = true }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(window.showsProjectSettings)
            Button("Project Settings…") { window.showsProjectSettings = true }
                .disabled(model.page == .all || window.showsNewProject || !model.isStarted)
        }
        .disabled(window.comparedTask != nil)
    }
}
