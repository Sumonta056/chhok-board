import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import SwiftUI
import Testing

extension ViewTests {
    @Suite(.serialized, .timeLimit(.minutes(2))) struct ProjectCommandsTests {
        private func isEnabled(_ menu: NSMenu, _ title: String) throws -> Bool {
            menu.update()
            return try #require(menu.items.first { $0.title == title }, "The menu does not have “\(title)”").isEnabled
        }

        @Test("T10-62 The commands for a new task, a new project and the project settings are off while the question is open")
        func commandsDuringTheQuestion() async throws {
            let panel = try await Panel(showsBoard: true)
            defer { panel.close() }
            panel.model.edit(key) { $0.description = "Mine\n" }
            try panel.write("Theirs\n")
            await panel.model.flush()
            try #require(panel.model.conflicts[key]?.fields == [.description])
            let titles = ["New Task", "New Project…", "Project Settings…"]
            let menu = NSHostingMenu(rootView: ProjectCommandItems(window: panel.state, model: panel.model))
            for title in titles { #expect(try isEnabled(menu, title)) }

            panel.state.comparedTask = key
            await panel.settle()
            for (number, title) in titles.enumerated() {
                if number > 0 { #expect(try !isEnabled(menu, title), "“\(title)” is not off") }
                if try isEnabled(menu, title) {
                    menu.performActionForItem(at: menu.indexOfItem(withTitle: title))
                    await panel.settle()
                }
            }
            panel.state.startQuickAdd(in: panel.model)
            #expect(panel.model.quickAdd == nil, "A new task starts behind the question")
            #expect(!panel.state.showsNewProject && !panel.state.showsProjectSettings)
            #expect(panel.state.comparedTask == key)

            panel.state.comparedTask = nil
            panel.state.showsNewProject = false
            panel.state.showsProjectSettings = false
            await panel.settle()
            for title in titles { #expect(try isEnabled(menu, title), "“\(title)” stays off") }
            menu.performActionForItem(at: menu.indexOfItem(withTitle: "New Task"))
            #expect(panel.model.quickAdd != nil)
        }
    }
}
