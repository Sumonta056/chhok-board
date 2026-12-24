@testable import ChhokBoardKit
import Foundation
import Testing

private struct Trouble: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let start: @Sendable (TemporaryBoard) -> Void
    let repair: @Sendable (TemporaryBoard) -> Void
}

private let original = "---\ntitle: Task t1\nstatus: To Do\norder: 1000\n---\n"

private let troubles = [
    Trouble(
        testDescription: "read-only file",
        start: { $0.setPermissions(0o444, of: "home/t1.md") },
        repair: { $0.setPermissions(0o644, of: "home/t1.md") }
    ),
    Trouble(
        testDescription: "broken header",
        start: { $0.write("home/t1.md", original.replacingOccurrences(of: "order: 1000\n", with: "order: 1000\n<<<<<<< HEAD\n")) },
        repair: { $0.write("home/t1.md", original) }
    ),
]

private let agentProjects = [
    "---\nname: Home\nstatuses:\n  - Backlog | blue\n  - In Progress | amber\n  - Done | green | closed\n---\n",
    "---\nname: Home\nstatuses:\n  - In Progress | amber\n  - Done | green | closed\n---\n",
]

@MainActor
@Suite(.mainActorLimit, .timeLimit(.minutes(1))) struct LostEditsTests {
    private let board = TemporaryBoard()
    private let key = TaskKey(project: "home", id: "t1")

    private func names(_ model: BoardModel) -> [String] {
        model.columns(of: "home").map(\.status.name)
    }

    private func isReadable(_ message: String) -> Bool {
        !message.isEmpty && !["ChhokBoardKit", "DiskError", "StatusError"].contains { message.contains($0) }
    }

    private func save(_ field: NameEdits.Field, of edits: inout NameEdits, to model: BoardModel) async throws -> String? {
        let sent = edits.send(field, isRequested: false)
        let text = try #require(sent)
        var message: String?
        var isGone = false
        do {
            switch field {
            case .project: try await model.editProject("home") { $0.name = text }
            case .status(let status): try await model.renameStatus(model.statusName(of: status), to: text, in: "home")
            case .newStatus: try await model.editProject("home") { try $0.addStatus(text) }
            }
        } catch {
            message = error.localizedDescription
        }
        if case .status(let status) = field { isGone = !model.hasStatus(status) }
        edits.finish(field, text: text, error: message, isGone: isGone)
        return message
    }

    @Test("T09-48 A move that cannot be saved keeps its new Status, and is saved after the repair",
          arguments: troubles, [false, true])
    fileprivate func unsavedMoveKeepsTheStatus(_ trouble: Trouble, _ isSavedBefore: Bool) async throws {
        let model = try await makeModel(board)
        trouble.start(board)
        let project = board.read("home/project.md")
        model.setStatus("In Progress", for: key)
        if isSavedBefore { await model.flush() }

        #expect(try await !model.removeStatusIfEmpty("In Progress", in: "home"))
        #expect(names(model) == ["To Do", "In Progress", "Done"])
        #expect(model.taskCount(of: "In Progress", in: "home") == 1)
        #expect(model.tasks[key]?.status == "In Progress")
        #expect(model.hasUnsavedEdits)
        #expect(board.read("home/project.md") == project)

        trouble.repair(board)
        await model.flush()
        #expect(board.read("home/t1.md").contains("status: In Progress\n"))
        #expect(!model.hasUnsavedEdits)
        #expect(model.conflicts.isEmpty)
    }

    @Test("T09-48 An unsaved edit of a Task in a different Status or Project does not stop the remove", arguments: troubles)
    fileprivate func otherUnsavedEditsDoNotStopTheRemove(_ trouble: Trouble) async throws {
        let model = try await makeModel(board)
        board.write("work/project.md", "---\nname: Work\n---\n")
        board.write("work/w1.md", "---\ntitle: Work\nstatus: To Do\n---\n")
        await model.reload()
        trouble.start(board)
        board.setPermissions(0o444, of: "work/w1.md")
        model.setStatus("Done", for: key)
        model.setStatus("In Progress", for: TaskKey(project: "work", id: "w1"))

        #expect(try await model.removeStatusIfEmpty("In Progress", in: "home"))
        #expect(names(model) == ["To Do", "Done"])
        #expect(model.tasks[key]?.status == "Done")
        #expect(model.taskCount(of: "In Progress", in: "work") == 1)

        trouble.repair(board)
        board.setPermissions(0o644, of: "work/w1.md")
        await model.flush()
        #expect(board.read("home/t1.md").contains("status: Done\n"))
        #expect(board.read("work/w1.md").contains("status: In Progress\n"))
    }

    @Test("T09-49 A name for a Status that an Agent renames or removes goes away after its error, and the other names stay",
          arguments: agentProjects)
    func nameOfAMissingStatusGoesAway(_ agentProject: String) async throws {
        let model = try await makeModel(board)
        let missing = NameEdits.Field.status(model.statusID(of: "To Do", in: "home"))
        let other = NameEdits.Field.status(model.statusID(of: "In Progress", in: "home"))
        var edits = NameEdits()
        edits.type("Next", in: missing)
        edits.type("Doing", in: other)
        edits.type("House", in: .project)
        edits.type("Review", in: .newStatus)
        board.write("home/project.md", agentProject)
        #expect(edits.text(of: missing) == "Next")

        let message = try await save(missing, of: &edits, to: model)
        #expect(isReadable(try #require(message)))
        #expect(edits.text(of: missing) == nil)
        #expect(edits.error == nil)
        #expect(Set(edits.unsavedFields) == [other, .project, .newStatus])
        #expect(edits.text(of: other) == "Doing")
        #expect(edits.text(of: .project) == "House")
        #expect(edits.text(of: .newStatus) == "Review")
        #expect(board.read("home/project.md") == agentProject)

        for field in edits.unsavedFields { #expect(try await save(field, of: &edits, to: model) == nil) }
        #expect(edits.unsavedFields.isEmpty)
        let project = try #require(try await BoardDisk(root: board.root).load().projects.first)
        #expect(project.name == "House")
        let first = agentProject.contains("Backlog") ? ["Backlog"] : []
        #expect(project.statuses.map(\.name) == first + ["Doing", "Review", "Done"])
    }

    @Test("T09-49 A refused name for a Status that still exists stays with its error")
    func refusedTextStays() async throws {
        let model = try await makeModel(board)
        let field = NameEdits.Field.status(model.statusID(of: "To Do", in: "home"))
        var edits = NameEdits()
        edits.type("Done", in: field)
        let message = try await save(field, of: &edits, to: model)
        #expect(message == StatusError.duplicateName.localizedDescription)
        #expect(edits.text(of: field) == "Done")
        #expect(edits.error == message)
        #expect(edits.unsavedFields == [field])
    }

    @Test("T09-49 Text that the person types during the failed save goes away too when the Status is gone")
    func laterTextOfAMissingStatusGoesAway() async throws {
        let model = try await makeModel(board)
        let field = NameEdits.Field.status(model.statusID(of: "To Do", in: "home"))
        var edits = NameEdits()
        edits.type("Ne", in: field)
        let sent = edits.send(field, isRequested: false)
        #expect(sent == "Ne")
        edits.type("Next", in: field)
        edits.finish(field, text: "Ne", error: "Gone", isGone: true)
        #expect(edits.text(of: field) == nil)
        #expect(edits.unsavedFields.isEmpty)
        #expect(edits.error == nil)
    }

    @Test("T09-49 A row has its Status after a rename in the app, and not after a remove or when a different row has the name")
    func rowKnowsItsStatus() async throws {
        let model = try await makeModel(board)
        let rows = ["To Do", "In Progress", "Done"].map { model.statusID(of: $0, in: "home") }
        #expect(rows.allSatisfy { model.hasStatus($0) })
        #expect(!model.hasStatus(model.statusID(of: "To Do", in: "gone")))

        try await model.renameStatus("To Do", to: "Next", in: "home")
        #expect(rows.allSatisfy { model.hasStatus($0) })
        #expect(try await model.removeStatusIfEmpty("In Progress", in: "home"))
        #expect(rows.map { model.hasStatus($0) } == [true, false, true])
        try await model.renameStatus("Next", to: "In Progress", in: "home")
        #expect(rows.map { model.hasStatus($0) } == [true, false, true])
    }
}
