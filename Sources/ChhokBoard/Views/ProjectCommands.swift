import ChhokBoardKit
import SwiftUI

struct ProjectCommands: Commands {
    let window: WindowState
    let model: BoardModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Task") { window.startQuickAdd(in: model) }
                .keyboardShortcut("n")
            Button("New Project…") { window.showsNewProject = true }
                .keyboardShortcut("n", modifiers: [.command, .shift])
        }
    }
}
