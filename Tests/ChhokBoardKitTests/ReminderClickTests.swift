@testable import ChhokBoardKit
import Foundation
import Testing

@MainActor
@Suite(.mainActorLimit, .timeLimit(.minutes(5))) struct ReminderClickTests {
    private let board = TemporaryBoard()
    private let key = TaskKey(project: "home", id: "t1")
    private let good = "---\ntitle: Buy milk\nstatus: To Do\ndue: 2099-01-01\n---\n"
    private let project = "---\nname: Home\n---\n"

    private func model() -> BoardModel {
        BoardModel(disk: BoardDisk(root: board.root), saveDelay: .seconds(60), changes: { _ in AsyncStream { _ in } })
    }

    private func breakFile(_ name: String) -> String {
        let text = name == "t1.md" ? good : project
        return text.replacing("---\n", with: "---\n<<<<<<< HEAD\n", maxReplacements: 1)
    }

    @Test("T15-30 A click on the Reminder of a Task with a broken file shows a message and opens no Task",
          arguments: ["t1.md", "project.md"], [false, true])
    func clickOnABrokenTask(file: String, isClickBeforeTheLoad: Bool) async throws {
        board.write("home/project.md", project)
        board.write("home/t1.md", good)
        board.write("home/\(file)", breakFile(file))
        let model = model()
        if isClickBeforeTheLoad { model.openReminder("home/t1") }
        await model.start()
        try #require(model.tasks[key] == nil)
        if !isClickBeforeTheLoad { model.openReminder("home/t1") }
        #expect(model.notice?.text == "The task of this reminder cannot be read")
        #expect(model.openTask == nil)
        #expect(board.read("home/\(file)") == breakFile(file))
    }

    @Test("T15-30 A click after an Agent breaks the file shows the message, and a click after the repair opens the Task")
    func clickAfterTheRepair() async throws {
        board.write("home/project.md", project)
        board.write("home/t1.md", good)
        let model = model()
        await model.start()
        board.write("home/t1.md", breakFile("t1.md"))
        await model.reload()
        model.openReminder("home/t1")
        #expect(model.notice?.text == "The task of this reminder cannot be read")
        #expect(model.openTask == nil)

        board.write("home/t1.md", good)
        await model.reload()
        #expect(model.openTask == nil)
        model.openReminder("home/t1")
        #expect(model.openTask == key)
        #expect(model.page == .project("home"))
    }

    @Test("T15-30 A click on the Reminder of a removed Task has another message than a broken file")
    func clickOnARemovedTask() async throws {
        board.write("home/project.md", project)
        let model = model()
        await model.start()
        model.openReminder("home/t1")
        #expect(model.notice?.text == "The task of this reminder was removed")
        #expect(model.openTask == nil)
    }
}
