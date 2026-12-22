import SwiftUI

struct ProjectCommands: Commands {
    let window: WindowState

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Project…") { window.showsNewProject = true }
                .keyboardShortcut("n", modifiers: [.command, .shift])
        }
    }
}
