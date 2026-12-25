@testable import ChhokBoardKit
import Foundation
import Testing

@MainActor
private final class SettingsSheet {
    var edits = NameEdits()
    private let model: BoardModel
    private var lastWork: Task<Void, Never>?
    private(set) var errors: [String] = []

    init(_ model: BoardModel) {
        self.model = model
    }

    func rename(_ status: StatusID, to text: String) {
        edits.type(text, in: .status(status))
        save(status)
    }

    func save(_ status: StatusID) {
        guard let text = edits.send(.status(status), isRequested: false) else { return }
        run { [self] in
            let error = await attempt {
                try await model.renameStatus(model.statusName(of: status), to: text, in: "home")
            }
            edits.finish(.status(status), text: text, error: error)
        }
    }

    func change(_ change: @escaping (BoardModel) async throws -> Void) {
        run { [self] in _ = await attempt { try await change(model) } }
    }

    func finish() async {
        await lastWork?.value
    }

    private func run(_ step: @escaping () async -> Void) {
        let last = lastWork
        lastWork = Task {
            await last?.value
            await step()
        }
    }

    private func attempt(_ step: () async throws -> Void) async -> String? {
        do {
            try await step()
            return nil
        } catch {
            errors.append(error.localizedDescription)
            return error.localizedDescription
        }
    }
}

private struct WaitingChange: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let expected: [String]
    let run: @MainActor @Sendable (BoardModel, StatusID, StatusID) async throws -> Void
}

private let waitingChanges = [
    WaitingChange(
        testDescription: "color", expected: ["Next | pink", "In Progress | amber", "Shipped | green | closed"],
        run: { model, status, _ in
            try await model.editProject("home") { $0.setColor(.pink, for: model.statusName(of: status)) }
        }
    ),
    WaitingChange(
        testDescription: "close", expected: ["Next | blue | closed", "In Progress | amber", "Shipped | green | closed"],
        run: { model, status, _ in
            try await model.editProject("home") { try $0.setClosed(true, for: model.statusName(of: status)) }
        }
    ),
    WaitingChange(
        testDescription: "move", expected: ["In Progress | amber", "Next | blue", "Shipped | green | closed"],
        run: { model, status, _ in
            try await model.editProject("home") { project in
                let name = model.statusName(of: status)
                guard let index = project.statuses.firstIndex(where: { $0.name == name }) else { return }
                project.moveStatus(from: index, to: index + 1)
            }
        }
    ),
    WaitingChange(
        testDescription: "remove", expected: ["In Progress | amber", "Shipped | green | closed"],
        run: { model, status, other in
            #expect(try await !model.removeStatusIfEmpty(model.statusName(of: status), in: "home"))
            try await model.removeStatus(
                model.statusName(of: status), movingTasksTo: model.statusName(of: other), in: "home"
            )
        }
    ),
]

@MainActor
@Suite(.mainActorLimit, .timeLimit(.minutes(1))) struct NameEditsTests {
    private let board = TemporaryBoard()

    private func statuses() async throws -> [String] {
        let project = try #require(try await BoardDisk(root: board.root).load().projects.first)
        return project.statuses.map { "\($0.name) | \($0.color.rawValue)\($0.closed ? " | closed" : "")" }
    }

    private func ids(_ model: BoardModel) -> [StatusID] {
        model.projects[0].statuses.map { model.statusID(of: $0.name, in: "home") }
    }

    private func letOthersRun() async {
        for _ in 0..<50 { await Task.yield() }
    }

    @Test("T09-45 Names that the person types fast in three fields are all saved, also when one uses the old name of another", arguments: [
        ["Ideas", "Doing", "Shipped"], ["Ideas", "To Do", "In Progress"], ["Ideas\u{A0}", " Doing", "DONE"],
    ])
    func threeFastNames(_ names: [String]) async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        let sheet = SettingsSheet(model)
        let rows = ids(model)
        try await held.whileBusy {
            for (row, name) in zip(rows, names) { sheet.rename(row, to: name) }
            await letOthersRun()
        }
        await sheet.finish()

        let clean = names.map(\.cleanName)
        #expect(sheet.errors == [])
        #expect(try await statuses() == ["\(clean[0]) | blue", "\(clean[1]) | amber", "\(clean[2]) | green | closed"])
        #expect(model.projects[0].statuses.map(\.name) == clean)
        #expect(rows.map { model.statusName(of: $0) } == clean)
        #expect(ids(model) == rows)
        #expect(sheet.edits.unsavedFields.isEmpty)
        #expect(sheet.edits.error == nil)
        for id in ["t1", "t2", "t3"] { #expect(board.read("home/\(id).md").contains("status: \(clean[0])\n")) }
    }

    @Test("T09-45 A refused name keeps its text and its error while a different name is saved, and a new text is saved later")
    func refusedNameKeepsItsText() async throws {
        let model = try await makeModel(board)
        let sheet = SettingsSheet(model)
        let rows = ids(model)
        sheet.rename(rows[0], to: "done")
        sheet.rename(rows[1], to: "Doing")
        await sheet.finish()
        #expect(try await statuses() == ["To Do | blue", "Doing | amber", "Done | green | closed"])
        #expect(sheet.edits.text(of: .status(rows[0])) == "done")
        #expect(sheet.edits.text(of: .status(rows[1])) == nil)
        #expect(sheet.edits.error == StatusError.duplicateName.localizedDescription)
        #expect(sheet.edits.unsavedFields == [.status(rows[0])])
        #expect(model.statusName(of: rows[0]) == "To Do")

        sheet.rename(rows[0], to: "Next")
        await sheet.finish()
        #expect(try await statuses() == ["Next | blue", "Doing | amber", "Done | green | closed"])
        #expect(sheet.edits.error == nil)
        #expect(sheet.edits.unsavedFields.isEmpty)
    }

    @Test("T09-45 A change that waits behind a rename applies to the renamed Status", arguments: waitingChanges)
    fileprivate func changeBehindARename(_ change: WaitingChange) async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        let sheet = SettingsSheet(model)
        let rows = ids(model)
        try await held.whileBusy {
            sheet.rename(rows[0], to: "Next")
            sheet.rename(rows[2], to: "Shipped")
            sheet.change { try await change.run($0, rows[0], rows[2]) }
            await letOthersRun()
        }
        await sheet.finish()
        #expect(sheet.errors == [])
        #expect(try await statuses() == change.expected)
        #expect(model.projects[0].statuses.map(\.name) == change.expected.map { String($0.prefix { $0 != "|" }).cleanName })
        let status = change.expected.contains { $0.hasPrefix("Next") } ? "Next" : "Shipped"
        #expect(model.tasks[TaskKey(project: "home", id: "t1")]?.status == status)
    }

    @Test("T09-45 A color change behind two renames goes to the Status of its row, and not to the one that has the old name now")
    func colorAfterTheNameMovesToAnotherStatus() async throws {
        let model = try await makeModel(board)
        let sheet = SettingsSheet(model)
        let rows = ids(model)
        sheet.rename(rows[0], to: "Ideas")
        sheet.rename(rows[1], to: "To Do")
        sheet.change { try await waitingChanges[0].run($0, rows[0], rows[2]) }
        await sheet.finish()
        #expect(try await statuses() == ["Ideas | pink", "To Do | amber", "Done | green | closed"])
    }

    @Test("T09-45 Text that the person types while the same field is saved stays, and the next save has it")
    func typingWhileTheFieldIsSaved() async throws {
        let held = HeldDisk(board)
        let model = try await makeModel(board, disk: held.disk)
        let sheet = SettingsSheet(model)
        let row = ids(model)[0]
        try await held.whileBusy {
            sheet.rename(row, to: "Ne")
            await letOthersRun()
            sheet.edits.type("Next", in: .status(row))
        }
        await sheet.finish()
        #expect(sheet.edits.text(of: .status(row)) == "Next")
        #expect(try await statuses()[0] == "Ne | blue")
        sheet.save(row)
        await sheet.finish()
        #expect(try await statuses()[0] == "Next | blue")
        #expect(sheet.edits.unsavedFields.isEmpty)
        #expect(ids(model)[0] == row)
    }

    @Test("T09-45 The same text is sent one time, and again after an error")
    func sameTextIsSentOnce() {
        let field = NameEdits.Field.project
        var edits = NameEdits()
        edits.type("House", in: field)
        #expect(edits.send(field, isRequested: false) == "House")
        #expect(edits.send(field, isRequested: true) == nil)
        edits.finish(field, text: "House", error: "No")
        #expect(edits.error == "No")
        #expect(edits.text(of: field) == "House")
        #expect(edits.send(field, isRequested: true) == "House")
        edits.finish(field, text: "House", error: nil)
        #expect(edits.error == nil)
        #expect(edits.text(of: field) == nil)
    }

    @Test("T09-45 A new Status with the old name of a renamed Status is a different row")
    func newStatusWithAnOldName() async throws {
        let model = try await makeModel(board)
        let old = ids(model)[0]
        try await model.renameStatus("To Do", to: "Next", in: "home")
        try await model.editProject("home") { try $0.addStatus("To Do") }
        let new = model.statusID(of: "To Do", in: "home")
        #expect(new != old)
        #expect(model.statusName(of: old) == "Next")
        #expect(model.statusName(of: new) == "To Do")
        #expect(Set(ids(model)).count == 4)
    }
}
