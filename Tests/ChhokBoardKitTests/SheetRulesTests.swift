@testable import ChhokBoardKit
import Foundation
import Testing

@MainActor
@Suite(.mainActorLimit, .timeLimit(.minutes(1))) struct SheetRulesTests {
    private let board = TemporaryBoard()

    private func isReadable(_ text: String) -> Bool {
        !text.isEmpty && !["ChhokBoardKit", "DiskError"].contains { text.contains($0) }
    }

    private func sent(_ edits: inout NameEdits, _ field: NameEdits.Field = .newStatus, isRequested: Bool) -> String? {
        edits.send(field, isRequested: isRequested)
    }

    private func editsAfterASavedName() -> NameEdits {
        var edits = NameEdits()
        edits.type("Review", in: .newStatus)
        let first = sent(&edits, isRequested: false)
        #expect(first == "Review")
        edits.finish(.newStatus, text: "Review", error: nil)
        #expect(edits.text(of: .newStatus) == nil)
        return edits
    }

    @Test("T09-56 The name of a row follows a rename, and a row whose Status is gone gives an error")
    func existingName() async throws {
        let model = try await makeModel(board)
        let row = model.statusID(of: "To Do", in: "home")
        #expect(try model.existingName(of: row) == "To Do")
        try await model.renameStatus("To Do", to: "Next", in: "home")
        #expect(try model.existingName(of: row) == "Next")

        board.write("home/project.md", "---\nname: Home\nstatuses:\n  - In Progress | amber\n  - Done | green | closed\n---\n")
        await model.reload()
        let error = #expect(throws: (any Error).self) { try model.existingName(of: row) }
        #expect(isReadable(try #require(error).localizedDescription))
    }

    @Test("T09-56 An old typed name, color or remove for a row whose Status is gone does not change the Status that has its name now")
    func oldRowDoesNotChangeADifferentStatus() async throws {
        let model = try await makeModel(board)
        let old = model.statusID(of: "In Progress", in: "home")
        let row = model.statusID(of: "To Do", in: "home")
        board.write("home/project.md", "---\nname: Home\nstatuses:\n  - To Do | blue\n  - Later | teal\n  - Done | green | closed\n---\n")
        await model.reload()
        try await model.renameStatus("To Do", to: "In Progress", in: "home")
        let project = board.read("home/project.md")

        await #expect(throws: (any Error).self) {
            try await model.renameStatus(model.existingName(of: old), to: "Doing", in: "home")
        }
        await #expect(throws: (any Error).self) {
            try await model.editProject("home") { $0.setColor(.pink, for: try model.existingName(of: old)) }
        }
        await #expect(throws: (any Error).self) {
            try await model.removeStatus(model.existingName(of: old), movingTasksTo: "Done", in: "home")
        }
        #expect(board.read("home/project.md") == project)
        #expect(try model.existingName(of: row) == "In Progress")
        #expect(model.taskCount(of: "In Progress", in: "home") == 3)
    }

    @Test("T09-56 An empty request directly after a name was sent is no error, and the next empty request is one")
    func emptyRequestAfterASentName() {
        var edits = editsAfterASavedName()
        let first = sent(&edits, isRequested: true)
        #expect(first == nil)
        let second = sent(&edits, isRequested: true)
        #expect(second == "")
    }

    @Test("T09-56 An empty request while the sent name is still being saved is no error")
    func emptyRequestDuringTheSave() {
        var edits = NameEdits()
        edits.type("Review", in: .newStatus)
        let first = sent(&edits, isRequested: false)
        #expect(first == "Review")
        let second = sent(&edits, isRequested: true)
        #expect(second == nil)
        #expect(edits.text(of: .newStatus) == "Review")
    }

    @Test("T09-56 An empty request is an error when no name was sent before it, or when a different field was sent")
    func emptyRequestWithoutASentName() {
        var edits = NameEdits()
        let first = sent(&edits, isRequested: true)
        #expect(first == "")
        edits.type("House", in: .project)
        let name = sent(&edits, .project, isRequested: false)
        #expect(name == "House")
        edits.finish(.project, text: "House", error: nil)
        let second = sent(&edits, isRequested: true)
        #expect(second == "")
    }

    @Test("T09-56 An empty request after a requested name is an error")
    func emptyRequestAfterARequestedName() {
        var edits = NameEdits()
        edits.type("Review", in: .newStatus)
        let first = sent(&edits, isRequested: true)
        #expect(first == "Review")
        edits.finish(.newStatus, text: "Review", error: nil)
        let second = sent(&edits, isRequested: true)
        #expect(second == "")
    }

    @Test("T09-56 An empty request is an error again after the focus goes to a different field")
    func emptyRequestAfterTheFocusMoves() {
        var edits = editsAfterASavedName()
        edits.forgetSentName()
        let text = sent(&edits, isRequested: true)
        #expect(text == "")
    }

    @Test("T09-56 An empty request is an error again after the person types and clears the field")
    func emptyRequestAfterNewText() {
        var edits = editsAfterASavedName()
        edits.type("Later", in: .newStatus)
        let isDiscarded = edits.discard(.newStatus)
        #expect(isDiscarded)
        let text = sent(&edits, isRequested: true)
        #expect(text == "")
    }

    @Test("T09-56 An empty request is an error again after the sent name was refused")
    func emptyRequestAfterARefusedName() {
        var edits = NameEdits()
        edits.type("Done", in: .newStatus)
        let first = sent(&edits, isRequested: false)
        #expect(first == "Done")
        edits.finish(.newStatus, text: "Done", error: "No")
        #expect(edits.error == "No")
        let isDiscarded = edits.discard(.newStatus)
        #expect(isDiscarded)
        let second = sent(&edits, isRequested: true)
        #expect(second == "")
    }

    @Test("T09-56 The reason why a Status stays names only the Tasks of this Status that cannot be saved")
    func saveErrorOfTasksLeaving() async throws {
        let model = try await makeModel(board)
        board.write("home/t2.md", "---\ntitle: Task t2\nstatus: In Progress\norder: 2000\n---\n")
        board.write("work/project.md", "---\nname: Work\n---\n")
        board.write("work/w1.md", "---\ntitle: Task w1\nstatus: To Do\n---\n")
        await model.reload()
        let paths = ["home/t1.md", "home/t2.md", "work/w1.md"]
        for path in paths { board.setPermissions(0o444, of: path) }
        for (project, id) in [("home", "t1"), ("home", "t2"), ("home", "t3"), ("work", "w1")] {
            model.setStatus("Done", for: TaskKey(project: project, id: id))
        }
        #expect(model.saveError(ofTasksLeaving: "To Do", in: "home") == nil)
        await model.flush()

        let text = try #require(model.saveError(ofTasksLeaving: "To Do", in: "home"))
        #expect(isReadable(text))
        #expect(text.contains("Task t1"))
        #expect(!text.contains("Task t2") && !text.contains("Task t3") && !text.contains("Task w1"))
        #expect(model.saveError(ofTasksLeaving: "In Progress", in: "home")?.contains("Task t2") == true)
        #expect(model.saveError(ofTasksLeaving: "To Do", in: "work")?.contains("Task w1") == true)
        #expect(model.saveError(ofTasksLeaving: "Done", in: "home") == nil)

        for path in paths { board.setPermissions(0o644, of: path) }
        await model.flush()
        #expect(model.saveError(ofTasksLeaving: "To Do", in: "home") == nil)
    }
}
