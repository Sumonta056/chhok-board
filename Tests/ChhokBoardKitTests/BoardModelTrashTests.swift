@testable import ChhokBoardKit
import Foundation
import Observation
import Synchronization
import Testing

final class TestTrash: Sendable {
    enum Refusal: Sendable { case nothing, folders, all }

    private struct State {
        var refusal = Refusal.nothing
        var isHeld = false
        var isBusy = false
        var items: [URL] = []
        var beforeRefusal: @Sendable () -> Void = {}
        var afterMove: @Sendable () -> Void = {}
    }

    private final class Box: Sendable {
        let state = Mutex(State())
        let gate = DispatchSemaphore(value: 0)
    }

    let disk: BoardDisk
    private let folder: TemporaryBoard
    private let box: Box

    init(_ board: TemporaryBoard) {
        let folder = TemporaryBoard()
        let box = Box()
        self.folder = folder
        self.box = box
        disk = BoardDisk(root: board.root, newID: { used in
            used.contains("t1") ? BoardTask.newID(avoiding: used) : "t1"
        }, moveToTrash: { url in
            let isHeld = box.state.withLock { state in
                state.isBusy = state.isHeld
                return state.isHeld
            }
            if isHeld { _ = box.gate.wait(timeout: .now() + 20) }
            let refusal = box.state.withLock { $0.refusal }
            guard refusal != .all, refusal != .folders || !isFolder(url) else {
                box.state.withLock { $0.beforeRefusal }()
                throw CocoaError(.featureUnsupported)
            }
            let parent = folder.root.appending(component: UUID().uuidString)
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false)
            let item = parent.appending(component: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: item)
            box.state.withLock { $0.items.append(item) }
            box.state.withLock { $0.afterMove }()
            return item
        })
    }

    var isBusy: Bool { box.state.withLock { $0.isBusy } }

    var items: [URL] {
        box.state.withLock { $0.items }.filter { exists($0) }
    }

    func refuse(_ refusal: Refusal, after action: @escaping @Sendable () -> Void = {}) {
        box.state.withLock { state in
            state.refusal = refusal
            state.beforeRefusal = action
        }
    }

    func afterMove(_ action: @escaping @Sendable () -> Void) {
        box.state.withLock { $0.afterMove = action }
    }

    func hold() {
        box.state.withLock { $0.isHeld = true }
    }

    func release() {
        let wasBusy = box.state.withLock { state in
            let wasBusy = state.isBusy
            state.isHeld = false
            state.isBusy = false
            return wasBusy
        }
        if wasBusy { box.gate.signal() }
    }

    func remove(_ item: URL) throws {
        try #require(item.path.hasPrefix(folder.root.path + "/"))
        try FileManager.default.removeItem(at: item)
    }
}

private func exists(_ url: URL) -> Bool {
    (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
}

private func isFolder(_ url: URL) -> Bool {
    let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
    return attributes?[.type] as? FileAttributeType == .typeDirectory
}

@MainActor
private final class MessageLog {
    private let model: BoardModel
    private var texts: [String] = []
    private var last: UUID?

    init(_ model: BoardModel) {
        self.model = model
        watch()
    }

    func finish() async -> [String] {
        for _ in 0..<50 { await Task.yield() }
        return texts
    }

    private func watch() {
        withObservationTracking { _ = model.notice } onChange: { [weak self] in
            Task { @MainActor in
                self?.read()
                self?.watch()
            }
        }
    }

    private func read() {
        guard let notice = model.notice, notice.id != last else { return }
        last = notice.id
        texts.append(notice.text)
    }
}

private let original = "---\ntitle: Task t1\nstatus: To Do\norder: 1000\n---\n"
private let movedText = "Task moved to the Trash"
private let removedText = "The file of this task was removed"
private let removedSecondText = "The file of “Task t2” was removed"
private let alreadyRemovedText = "The file of the task was already removed"
private let failedTrashText = "The task could not be moved to the Trash. "
private let failedUndoText = "The task could not be restored. It is in the Trash."
private let emptiedTrashText = "The task could not be restored. It is not in the Trash."
private let unreadableProjectText = "The file of the task is back, but the Project cannot be read."

@MainActor
@Suite(.mainActorLimit, .serialized, .timeLimit(.minutes(1))) struct BoardModelTrashTests {
    private let board = TemporaryBoard()
    private let trash: TestTrash
    private let path = "home/t1.md"
    private let folder = "home/attachments/t1"
    private let key = TaskKey(project: "home", id: "t1")
    private let second = TaskKey(project: "home", id: "t2")
    private let third = TaskKey(project: "home", id: "t3")

    init() {
        trash = TestTrash(board)
    }

    private func started(hasAttachments: Bool = false) async throws -> BoardModel {
        let model = try await makeModel(board, disk: trash.disk)
        if hasAttachments {
            board.write("\(folder)/x.png", "x")
            await model.reload()
            try #require(model.attachments[key]?.count == 1)
        }
        model.openTask = key
        return model
    }

    private func content() -> [String: Data?] {
        board.items().mapValues(\.content)
    }

    private func remove(_ path: String) throws {
        try FileManager.default.removeItem(at: board.root.appending(path: path))
    }

    private func letOthersRun() async {
        for _ in 0..<50 { await Task.yield() }
    }

    private func moveToTrash(
        _ key: TaskKey, in model: BoardModel
    ) async throws -> @MainActor @Sendable () async -> Void {
        await model.trash(key)
        #expect(model.tasks[key] == nil)
        #expect(model.notice?.text == movedText)
        return try undoButton(in: model)
    }

    private func undo(in model: BoardModel) async throws {
        let undo = try undoButton(in: model)
        await undo()
    }

    private func undoButton(in model: BoardModel) throws -> @MainActor @Sendable () async -> Void {
        let notice = try #require(model.notice)
        let undo = try #require(notice.undo)
        return {
            model.closeNotice(notice)
            await undo()
        }
    }

    private func whileTrashIsBusy(
        with start: @escaping @MainActor @Sendable () async -> Void, _ action: () async -> Void
    ) async throws {
        trash.hold()
        let running = Task { await start() }
        let end = ContinuousClock.now + .seconds(5)
        while !trash.isBusy, .now < end { try await Task.sleep(for: .milliseconds(5)) }
        let wasBusy = trash.isBusy
        if wasBusy { await action() }
        trash.release()
        await running.value
        try #require(wasBusy, "The Trash got no item")
    }

    private func wait(until isTrue: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(20)
        while !isTrue(), .now < end { try await Task.sleep(for: .milliseconds(5)) }
        try #require(isTrue())
    }

    private func expectUndoFailed(_ model: BoardModel) {
        #expect(model.notice?.text == failedUndoText)
        #expect(model.tasks[key]?.title != "Task t1")
    }

    private func expectNotMoved(_ model: BoardModel, title: String = "Task t1") throws {
        #expect(model.tasks[key]?.title == title)
        #expect(model.columns(of: "home").flatMap(\.tasks).contains { $0.id == "t1" })
        #expect(model.openTask == key)
        #expect(trash.items.isEmpty)
        let notice = try #require(model.notice)
        #expect(!notice.text.isEmpty)
        #expect(notice.text != movedText)
        #expect(notice.undo == nil)
    }

    @Test("T07-01 T07-02 T07-03 A Task with an unsaved title goes to the Trash, and Undo restores and opens it",
          arguments: [false, true])
    func trashThenUndo(hasAttachments: Bool) async throws {
        let model = try await started(hasAttachments: hasAttachments)
        let attachments = model.attachments
        var expected = content()
        let edited = original.replacingOccurrences(of: "Task t1", with: "Edited")
        expected[path] = Data(edited.utf8)
        model.edit(key) { $0.title = "Edited" }
        let task = try #require(model.tasks[key])

        let undo = try await moveToTrash(key, in: model)
        #expect(model.openTask == nil)
        #expect(!model.hasUnsavedEdits)
        #expect(!content().keys.contains { $0.contains("t1") })
        #expect(trash.items.count == (hasAttachments ? 2 : 1))
        #expect(Set(model.tasks.keys) == [second, third])

        await undo()
        #expect(content() == expected)
        #expect(model.tasks[key] == task)
        #expect(model.attachments == attachments)
        #expect(model.openTask == key)
        #expect(model.saveError == nil)
        #expect(trash.items.isEmpty)
    }

    @Test("T07-02 Undo opens the Task on a page that shows it", arguments: [Page.all, .project("work")])
    func undoFromAnotherPage(_ page: Page) async throws {
        board.write("work/project.md", "---\nname: Work\n---\n")
        let model = try await started()
        let undo = try await moveToTrash(key, in: model)
        model.page = page
        await undo()
        #expect(model.openTask == key)
        #expect(model.page == .all || model.page == .project("home"))
    }

    @Test("T07-03 The open Task stays open when a different Task goes to the Trash")
    func anotherTaskIsOpen() async throws {
        let model = try await started()
        model.openTask = second
        _ = try await moveToTrash(key, in: model)
        #expect(model.openTask == second)
    }

    @Test("T07-04 A late edit and a late save after a trash do not write the file again")
    func lateSave() async throws {
        let model = try await started()
        model.edit(key) { $0.title = "Edited" }
        _ = try await moveToTrash(key, in: model)
        let before = content()
        model.setTitle("Late", for: key)
        model.setStatus("Done", for: key)
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        await model.reload()
        #expect(content() == before)
        #expect(model.tasks[key] == nil)
        #expect(model.saveError == nil)
    }

    @Test("T07-04 An edit during the trash does not write the file again, and Undo has each edit that was shown")
    func editDuringTheTrash() async throws {
        let model = try await started()
        var shown = ""
        try await whileTrashIsBusy(with: { await model.trash(key) }) {
            model.edit(key) { $0.title = "Late" }
            shown = model.tasks[key]?.title ?? "Task t1"
            await letOthersRun()
        }
        await model.flush()
        await model.reload()
        #expect(board.names(in: "home") == ["project.md", "t2.md", "t3.md"])
        #expect(model.tasks[key] == nil)
        #expect(!model.hasUnsavedEdits)
        #expect(model.saveError == nil)

        try await undo(in: model)
        await model.flush()
        #expect(model.tasks[key]?.title == shown)
        #expect(board.read(path) == original.replacingOccurrences(of: "Task t1", with: shown))
    }

    @Test("T07-04 A save that starts during the trash does not write the file again")
    func saveDuringTheTrash() async throws {
        let model = try await started()
        var flush: Task<Void, Never>?
        try await whileTrashIsBusy(with: { await model.trash(key) }) {
            model.edit(key) { $0.title = "Late" }
            flush = Task { await model.flush() }
            await letOthersRun()
        }
        await flush?.value
        await model.flush()
        #expect(board.names(in: "home") == ["project.md", "t2.md", "t3.md"])
        #expect(model.tasks[key] == nil)
        #expect(!model.hasUnsavedEdits)
    }

    @Test("T07-03 T07-04 An edit during the save before the trash is in the restored file")
    func editDuringTheSaveBeforeTheTrash() async throws {
        let model = try await started()
        model.edit(key) { $0.title = "First" }
        var shown = ""
        var running: Task<Void, Never>?
        try await whileTrashIsBusy(with: { [disk = trash.disk, third] in _ = try? await disk.trash(third) }) {
            running = Task { await model.trash(key) }
            await letOthersRun()
            model.edit(key) { $0.title = "Late" }
            shown = model.tasks[key]?.title ?? "First"
        }
        await running?.value
        await model.flush()
        #expect(board.names(in: "home") == ["project.md", "t2.md"])
        #expect(model.tasks[key] == nil)

        try await undo(in: model)
        await model.flush()
        #expect(model.tasks[key]?.title == shown)
        #expect(board.read(path) == original.replacingOccurrences(of: "Task t1", with: shown))
    }

    @Test("T07-04 A reload that starts before or during the trash does not bring the card back",
          arguments: [false, true])
    func reloadDuringTheTrash(startsBefore: Bool) async throws {
        let model = try await started()
        var others: [Task<Void, Never>] = []
        if startsBefore {
            try await whileTrashIsBusy(with: { [disk = trash.disk, third] in _ = try? await disk.trash(third) }) {
                others.append(Task { await model.reload() })
                await letOthersRun()
                others.append(Task { await model.trash(key) })
                await letOthersRun()
            }
        } else {
            try await whileTrashIsBusy(with: { await model.trash(key) }) {
                others.append(Task { await model.reload() })
                await letOthersRun()
            }
        }
        for other in others { await other.value }
        #expect(!board.names(in: "home").contains("t1.md"))
        #expect(model.tasks[key] == nil)
        #expect(model.notice?.undo != nil)
    }

    @Test("T07-26 When the last edit cannot be saved, the Task and the edit stay, and nothing goes to the Trash",
          arguments: ["broken file", "read-only file"])
    func editCannotBeSaved(_ fault: String) async throws {
        let model = try await started(hasAttachments: true)
        model.edit(key) { $0.title = "Mine" }
        let isBroken = fault == "broken file"
        if isBroken { board.write(path, "broken") } else { board.setPermissions(0o444, of: path) }
        let before = content()
        await model.trash(key)
        #expect(content() == before)
        try expectNotMoved(model, title: "Mine")
        #expect(model.hasUnsavedEdits)
        #expect(model.saveError != nil)

        if isBroken { board.write(path, original) } else { board.setPermissions(0o644, of: path) }
        await model.flush()
        #expect(model.saveError == nil)
        #expect(board.read(path) == original.replacingOccurrences(of: "Task t1", with: "Mine"))
    }

    @Test("T07-03 An edit of a different Task that cannot be saved does not stop the trash, and that edit stays")
    func anotherEditCannotBeSaved() async throws {
        let model = try await started()
        model.edit(second) { $0.title = "Mine" }
        board.write("home/t2.md", "broken")
        _ = try await moveToTrash(key, in: model)
        #expect(!board.names(in: "home").contains("t1.md"))
        #expect(model.tasks[second]?.title == "Mine")
        #expect(model.hasUnsavedEdits)
        #expect(model.saveError != nil)
    }

    @Test("T07-03 The text of the person in a conflict is not lost after a trash and Undo")
    func conflictStays() async throws {
        let model = try await started()
        model.edit(key) { $0.title = "Mine" }
        let theirs = original.replacingOccurrences(of: "Task t1", with: "Theirs")
        board.write(path, theirs)
        await model.trash(key)
        #expect(model.notice != nil)
        if model.notice?.undo != nil { try await undo(in: model) }
        #expect(board.read(path) == theirs)
        #expect(model.tasks[key]?.title == "Theirs")
        #expect(model.conflicts[key]?.mine.title == "Mine")
    }

    @Test("T07-05 Undo does not overwrite a new file with the same ID, and a message shows", arguments: [false, true])
    func undoDoesNotOverwrite(hasAttachments: Bool) async throws {
        let model = try await started(hasAttachments: hasAttachments)
        let undo = try await moveToTrash(key, in: model)
        board.write(path, "---\ntitle: New\nstatus: Done\n---\n")
        let before = content()
        await undo()
        expectUndoFailed(model)
        await model.flush()
        #expect(content() == before)
        #expect(trash.items.count == (hasAttachments ? 2 : 1))
        await model.reload()
        #expect(model.tasks[key]?.title == "New")
    }

    @Test("T07-06 Undo after the Trash was emptied shows a message and changes nothing", arguments: [false, true])
    func undoAfterTheTrashWasEmptied(hasAttachments: Bool) async throws {
        let model = try await started(hasAttachments: hasAttachments)
        let undo = try await moveToTrash(key, in: model)
        for item in trash.items { try trash.remove(item) }
        let before = content()
        await undo()
        #expect(model.notice?.text == emptiedTrashText)
        #expect(model.notice?.undo == nil)
        #expect(model.tasks[key] == nil)
        #expect(model.openTask == nil)
        #expect(content() == before)
    }

    @Test("T07-07 Undo without the Project folder shows a message, and the item stays in the Trash")
    func undoWithoutTheProjectFolder() async throws {
        let model = try await started(hasAttachments: true)
        let undo = try await moveToTrash(key, in: model)
        try remove("home")
        await undo()
        expectUndoFailed(model)
        #expect(model.openTask == nil)
        #expect(board.names(in: "") == guideFiles)
        #expect(trash.items.count == 2)
    }

    @Test("T07-08 T07-21 When an Agent removed the file, the card goes away and there is no Undo",
          arguments: [false, true])
    func trashOfAMissingFile(hasAttachments: Bool) async throws {
        let model = try await started(hasAttachments: hasAttachments)
        try remove(path)
        let before = content()
        await model.trash(key)
        #expect(model.tasks[key] == nil)
        #expect(model.openTask == nil)
        #expect(model.notice?.undo == nil)
        #expect(trash.items.isEmpty)
        await model.flush()
        #expect(content() == before)
        #expect(Set(model.tasks.keys) == [second, third])
    }

    @Test("T07-03 T07-08 An unsaved edit of a file that an Agent removed is in the Trash, and Undo restores it")
    func editOfAMissingFile() async throws {
        let model = try await started()
        model.edit(key) { $0.title = "Mine" }
        try remove(path)
        let undo = try await moveToTrash(key, in: model)
        #expect(!board.names(in: "home").contains("t1.md"))
        #expect(trash.items.count == 1)
        await undo()
        #expect(model.tasks[key]?.title == "Mine")
        #expect(board.read(path).contains("title: Mine\n"))
    }

    @Test("T07-09 After two Tasks go to the Trash, Undo brings back the last one")
    func undoOfTheLastTask() async throws {
        let model = try await started()
        _ = try await moveToTrash(key, in: model)
        let first = try #require(model.notice?.id)
        let undo = try await moveToTrash(second, in: model)
        #expect(model.notice?.id != first)
        await undo()
        #expect(model.openTask == second)
        #expect(Set(model.tasks.keys) == [second, third])
        #expect(board.names(in: "home") == ["project.md", "t2.md", "t3.md"])
        #expect(trash.items.map(\.lastPathComponent) == ["t1.md"])
    }

    @Test("T07-10 T07-17 When the Trash refuses an item, the Task stays on the Board and a message shows",
          arguments: [false, true])
    func trashRefuses(onlyFolders: Bool) async throws {
        let model = try await started(hasAttachments: true)
        model.edit(key) { $0.title = "Mine" }
        var expected = content()
        expected[path] = Data(original.replacingOccurrences(of: "Task t1", with: "Mine").utf8)
        trash.refuse(onlyFolders ? .folders : .all)
        await model.trash(key)
        #expect(content() == expected)
        try expectNotMoved(model, title: "Mine")

        model.edit(key) { $0.title = "Again" }
        await model.flush()
        #expect(board.read(path).contains("title: Again\n"))
        trash.refuse(.nothing)
        _ = try await moveToTrash(key, in: model)
        #expect(trash.items.count == 2)
    }

    @Test("T07-10 An edit that was shown during a refused trash is saved")
    func editDuringARefusedTrash() async throws {
        let model = try await started()
        trash.refuse(.all)
        var shown = ""
        try await whileTrashIsBusy(with: { await model.trash(key) }) {
            model.edit(key) { $0.title = "Late" }
            shown = model.tasks[key]?.title ?? "Task t1"
        }
        await model.flush()
        try expectNotMoved(model, title: shown)
        #expect(board.read(path) == original.replacingOccurrences(of: "Task t1", with: shown))
    }

    @Test("T07-16 A trash and Undo do not change the Task with the same ID in a different Project")
    func sameIDInTwoProjects() async throws {
        let model = try await started()
        let work = TaskKey(project: "work", id: "t1")
        board.write("work/project.md", "---\nname: Work\n---\n")
        board.write("work/t1.md", "---\ntitle: Work task\nstatus: To Do\n---\n")
        await model.reload()
        let before = content()
        let tasks = model.tasks
        let undoHome = try await moveToTrash(key, in: model)
        #expect(model.tasks[work]?.title == "Work task")
        let undoWork = try await moveToTrash(work, in: model)
        await undoHome()
        #expect(model.tasks[key]?.title == "Task t1")
        #expect(model.tasks[work] == nil)
        await undoWork()
        #expect(content() == before)
        #expect(model.tasks == tasks)
    }

    @Test("T07-18 Undo makes the attachments folder again, and the Task has its Attachments")
    func undoWithoutTheAttachmentsFolder() async throws {
        let model = try await started(hasAttachments: true)
        let before = content()
        let attachments = model.attachments
        let undo = try await moveToTrash(key, in: model)
        try remove("home/attachments")
        await undo()
        #expect(content() == before)
        #expect(model.attachments == attachments)
        #expect(model.openTask == key)
    }

    @Test("T07-19 Undo does not overwrite a new attachments folder, and a message shows")
    func undoKeepsTheNewAttachments() async throws {
        let model = try await started(hasAttachments: true)
        let undo = try await moveToTrash(key, in: model)
        board.write("\(folder)/x.png", "new")
        let before = content()
        await undo()
        expectUndoFailed(model)
        #expect(model.openTask == nil)
        #expect(content() == before)
        #expect(trash.items.count == 2)
    }

    @Test("T07-20 Undo without the Attachments in the Trash shows a message, and the Task file stays there")
    func undoWithoutTheTrashedAttachments() async throws {
        let model = try await started(hasAttachments: true)
        let undo = try await moveToTrash(key, in: model)
        let attachments = try #require(trash.items.first(where: isFolder))
        try trash.remove(attachments)
        let before = content()
        await undo()
        expectUndoFailed(model)
        #expect(model.openTask == nil)
        #expect(content() == before)
        #expect(trash.items.map(\.lastPathComponent) == ["t1.md"])
    }

    @Test("T07-22 A Task with a different letter case in its names comes back with its Attachments")
    func letterCase() async throws {
        let model = try await started()
        let key = TaskKey(project: "home", id: "t9")
        board.write("home/t9.MD", "---\ntitle: Nine\nstatus: Done\n---\n")
        board.write("home/Attachments/T9/x.png", "x")
        await model.reload()
        try #require(model.attachments[key]?.count == 1)
        let before = content()
        let attachments = model.attachments
        let undo = try await moveToTrash(key, in: model)
        #expect(!content().keys.contains { $0.lowercased().contains("t9") })
        await undo()
        #expect(content() == before)
        #expect(model.attachments == attachments)
        #expect(model.openTask == key)
    }

    @Test("T07-23 A second Undo of the same Task changes nothing and shows no false message", arguments: [false, true])
    func secondUndo(isAtTheSameTime: Bool) async throws {
        let model = try await started(hasAttachments: true)
        let before = content()
        let undo = try await moveToTrash(key, in: model)
        model.notice = nil
        if isAtTheSameTime {
            let first = Task { await undo() }
            let other = Task { await undo() }
            await first.value
            await other.value
            #expect(content() == before)
            #expect(model.tasks[key]?.title == "Task t1")
        } else {
            await undo()
            model.edit(key) { $0.title = "After" }
            await undo()
            #expect(model.tasks[key]?.title == "After")
            await model.flush()
            #expect(board.read(path) == original.replacingOccurrences(of: "Task t1", with: "After"))
        }
        #expect(model.openTask == key)
        #expect(model.notice?.text == nil)
        #expect(model.saveError == nil)
        #expect(trash.items.isEmpty)
    }

    @Test("T07-24 A second trash of the same Task keeps the Undo of the first one", arguments: [false, true])
    func secondTrash(isAtTheSameTime: Bool) async throws {
        let model = try await started()
        let before = content()
        if isAtTheSameTime {
            var other: Task<Void, Never>?
            try await whileTrashIsBusy(with: { await model.trash(key) }) {
                other = Task { await model.trash(key) }
                await letOthersRun()
            }
            await other?.value
        } else {
            await model.trash(key)
            await model.trash(key)
        }
        #expect(model.notice?.text == movedText)
        #expect(trash.items.count == 1)
        try await undo(in: model)
        #expect(content() == before)
        #expect(model.openTask == key)
    }

    @Test("T07-25 After the last Task with the Tag of the filter goes to the Trash, the filter has all Tags",
          arguments: [
              (nil, false, nil), (nil, true, nil), ("Bug", false, "Bug"), ("bug", false, "bug"),
          ] as [(String?, Bool, String?)])
    func tagFilterAfterATrash(_ other: String?, isFileMissing: Bool, _ expected: String?) async throws {
        let model = try await started()
        for (id, tag) in [("t1", "Bug"), ("t2", other ?? "Files")] {
            board.write("home/\(id).md", "---\ntitle: Task \(id)\nstatus: To Do\ntags: [\(tag)]\n---\n")
        }
        await model.reload()
        model.filter = BoardFilter(search: "task", priority: Priority.none, tag: "Bug")
        if isFileMissing { try remove(path) }
        await model.trash(key)
        #expect(model.tasks[key] == nil)
        #expect(model.filter == BoardFilter(search: "task", priority: Priority.none, tag: expected))
        #expect(!model.columns(of: "home").flatMap(\.tasks).isEmpty)
    }

    @Test("T07-28 The app has unfinished work until all items of the Task are in the Trash", arguments: [false, true])
    func finishWorkWaitsForTheTrash(isRefused: Bool) async throws {
        let model = try await started(hasAttachments: true)
        #expect(!model.hasUnfinishedWork)
        if isRefused { trash.refuse(.folders) }
        var isFinished = false
        var finish: Task<[String], Never>?
        try await whileTrashIsBusy(with: { await model.trash(key) }) {
            #expect(model.hasUnfinishedWork)
            finish = Task {
                await model.finishWork()
                isFinished = true
                #expect(!model.hasUnfinishedWork)
                return trash.items.map(\.lastPathComponent)
            }
            await letOthersRun()
            #expect(!isFinished)
        }
        try await wait { isFinished }
        #expect(await finish?.value == (isRefused ? [] : ["t1.md", "t1"]))
        #expect(board.names(in: "home").contains("t1.md") == isRefused)
        #expect(board.names(in: "home/attachments") == (isRefused ? ["t1"] : []))
    }

    @Test("T07-28 The app has unfinished work until an edit is saved, and a failed save does not block the end",
          arguments: [false, true])
    func finishWorkSavesEdits(isBroken: Bool) async throws {
        let model = try await started()
        model.edit(key) { $0.title = "Edited" }
        #expect(model.hasUnfinishedWork)
        if isBroken { board.write(path, "broken") }
        await model.finishWork()
        #expect(model.hasUnfinishedWork == isBroken)
        #expect(model.hasUnsavedEdits == isBroken)
        let edited = original.replacingOccurrences(of: "Task t1", with: "Edited")
        #expect(board.read(path) == (isBroken ? "broken" : edited))
    }

    @Test("T07-29 Undo without a Project file that can be read puts the files back and says so",
          arguments: [false, true])
    func undoWithoutTheProjectFile(isBroken: Bool) async throws {
        let model = try await started(hasAttachments: true)
        let project = board.read("home/project.md")
        let before = content()
        let undo = try await moveToTrash(key, in: model)
        if isBroken { board.write("home/project.md", "broken") } else { try remove("home/project.md") }
        await undo()
        #expect(model.notice?.text == unreadableProjectText)
        #expect(model.notice?.undo == nil)
        #expect(trash.items.isEmpty)

        board.write("home/project.md", project)
        #expect(content() == before)
        await model.reload()
        #expect(model.tasks[key]?.title == "Task t1")
        #expect(model.attachments[key]?.count == 1)
    }

    @Test("T07-30 Undo clears a filter that hides the Task, and keeps a filter that shows it", arguments: [
        ("Other", BoardFilter()), ("t1", BoardFilter(search: "t1")),
    ])
    func undoOfAHiddenTask(_ search: String, _ expected: BoardFilter) async throws {
        let model = try await started()
        let undo = try await moveToTrash(key, in: model)
        model.filter = BoardFilter(search: search)
        await undo()
        #expect(model.filter == expected)
        #expect(model.openTask == key)
        #expect(model.columns(of: "home").flatMap(\.tasks).contains { $0.id == "t1" })
    }

    @Test("T07-30 After a failed trash the board shows the changes of an Agent")
    func failedTrashShowsTheDisk() async throws {
        let model = try await started()
        board.write("home/t2.md", "---\ntitle: By an Agent\nstatus: Done\n---\n")
        board.write("home/t4.md", "---\ntitle: New\nstatus: To Do\n---\n")
        try remove("home/t3.md")
        trash.refuse(.all)
        await model.trash(key)
        try expectNotMoved(model)
        #expect(model.tasks.mapValues(\.title) == [
            key: "Task t1", second: "By an Agent", TaskKey(project: "home", id: "t4"): "New",
        ])
    }

    @Test("T07-30 When a file cannot go back to the folder, the message says that it is in the Trash",
          arguments: [false, true])
    func fileStaysInTheTrash(hasNewFile: Bool) async throws {
        let model = try await started(hasAttachments: true)
        trash.refuse(.folders) { [board, path] in
            if hasNewFile {
                board.write(path, "---\ntitle: New\nstatus: To Do\n---\n")
            } else {
                board.setPermissions(0o500, of: "home")
            }
        }
        defer { board.setPermissions(0o755, of: "home") }
        await model.trash(key)
        let notice = try #require(model.notice)
        #expect(notice.text.contains("“t1.md” is in the Trash."))
        #expect(notice.undo == nil)
        #expect(trash.items.map(\.lastPathComponent) == ["t1.md"])
        #expect(try trash.items.first.map { try String(contentsOf: $0, encoding: .utf8) } == original)
        #expect(model.tasks[key]?.title == (hasNewFile ? "New" : nil))
        #expect(board.names(in: folder) == ["x.png"])
    }

    @Test("T07-30 A new Task with the ID of a trashed Task has no Attachments and no conflict of the old Task")
    func newTaskWithTheSameID() async throws {
        let model = try await started(hasAttachments: true)
        model.edit(key) { $0.title = "Mine" }
        board.write(path, original.replacingOccurrences(of: "Task t1", with: "Theirs"))
        await model.flush()
        try #require(model.conflicts[key] != nil)
        _ = try await moveToTrash(key, in: model)
        await model.addTask(titled: "New", status: "To Do", in: "home")
        try #require(model.tasks[key]?.title == "New")
        #expect(model.attachments[key] == nil)
        #expect(model.conflicts[key] == nil)
    }

    @Test("T07-31 The app has unfinished work until Undo has brought back all items, or has failed",
          arguments: [false, true])
    func finishWorkWaitsForUndo(hasNewFile: Bool) async throws {
        let model = try await started(hasAttachments: true)
        let undo = try await moveToTrash(key, in: model)
        model.notice = nil
        #expect(!model.hasUnfinishedWork)
        if hasNewFile { board.write(path, "---\ntitle: New\nstatus: To Do\n---\n") }
        var isFinished = false
        var running: Task<Void, Never>?
        var finish: Task<[String], Never>?
        try await whileTrashIsBusy(with: { [disk = trash.disk, third] in _ = try? await disk.trash(third) }) {
            running = Task { await undo() }
            await letOthersRun()
            #expect(model.hasUnfinishedWork)
            #expect(!model.hasUnsavedEdits)
            finish = Task {
                await model.finishWork()
                isFinished = true
                #expect(!model.hasUnfinishedWork)
                return board.names(in: "home/attachments")
            }
            await letOthersRun()
            #expect(!isFinished)
        }
        try await wait { isFinished }
        #expect(await finish?.value == (hasNewFile ? [] : ["t1"]))
        await running?.value
        #expect(!model.hasUnfinishedWork)
        #expect(model.notice?.text == (hasNewFile ? failedUndoText : nil))
        #expect((board.read(path) == original) == !hasNewFile)
        let left = trash.items.map(\.lastPathComponent)
        #expect(left.sorted() == (hasNewFile ? ["t1", "t1.md", "t3.md"] : ["t3.md"]))
    }

    @Test("T07-32 After a failed move back the open Task closes, a different open Task stays, and the message stays",
          arguments: [false, true])
    func failedMoveBackClosesTheTask(isAnotherOpen: Bool) async throws {
        let model = try await started(hasAttachments: true)
        if isAnotherOpen { model.openTask = second }
        trash.refuse(.folders) { [board] in board.setPermissions(0o500, of: "home") }
        defer { board.setPermissions(0o755, of: "home") }
        await model.trash(key)
        #expect(model.tasks[key] == nil)
        #expect(model.openTask == (isAnotherOpen ? second : nil))
        #expect(model.notice?.text.contains("“t1.md” is in the Trash.") == true)
    }

    @Test("T07-33 While VoiceOver is on, a second Task replaces the notice, and Undo removes it")
    func noticeOfASecondTaskWithVoiceOver() async throws {
        let model = try await started()
        let timer = NoticeTimer()
        _ = try await moveToTrash(key, in: model)
        let first = try #require(model.notice)
        timer.show(first, in: model, isVoiceOverOn: true)
        try await timer.finishAll()
        #expect(model.notice?.id == first.id)

        let undo = try await moveToTrash(second, in: model)
        let next = try #require(model.notice)
        #expect(next.id != first.id)
        timer.show(next, in: model, isVoiceOverOn: true)
        try await timer.finishAll()
        #expect(model.notice?.id == next.id)

        model.closeNotice(next)
        await undo()
        try await timer.finishAll()
        #expect(model.notice == nil)
        #expect(model.openTask == second)
        #expect(Set(model.tasks.keys) == [second, third])
    }

    private enum Move: CaseIterable {
        case drop, down, right, status

        @MainActor
        func run(_ key: TaskKey, in model: BoardModel) {
            switch self {
            case .drop: model.move(key, to: "To Do", before: nil)
            case .down: model.nudge(key, .down)
            case .right: model.nudge(key, .right)
            case .status: model.setStatus("In Progress", for: key)
            }
        }
    }

    @Test("T07-35 A move of a Task on its way to the Trash changes nothing", arguments: Move.allCases)
    private func moveDuringTheTrash(_ move: Move) async throws {
        let model = try await started()
        for (id, status) in [("t2", "To Do"), ("t3", "To Do"), ("t4", "In Progress"), ("t5", "In Progress")] {
            board.write("home/\(id).md", "---\ntitle: Task \(id)\nstatus: \(status)\n---\n")
        }
        await model.reload()
        let tasks = model.tasks
        let files = content()
        try await whileTrashIsBusy(with: { await model.trash(key) }) {
            move.run(key, in: model)
            #expect(model.tasks == tasks)
            #expect(!model.hasUnsavedEdits)
            await letOthersRun()
        }
        await model.flush()
        await model.reload()
        #expect(model.tasks == tasks.filter { $0.key != key })
        #expect(content() == files.filter { $0.key != path })
        #expect(model.notice?.text == movedText)
    }

    @Test("T07-38 Only one message shows when an Agent removes the file during the trash", arguments: [
        (true, false), (false, true), (true, true),
    ])
    func agentRemovesTheFileDuringTheTrash(hasMove: Bool, isReloaded: Bool) async throws {
        let model = try await started()
        let log = MessageLog(model)
        var running: [Task<Void, Never>] = []
        try await whileTrashIsBusy(with: { [disk = trash.disk, third] in _ = try? await disk.trash(third) }) {
            if hasMove { model.move(key, to: "To Do", before: nil) }
            #expect(model.hasUnsavedEdits == hasMove)
            if isReloaded { running.append(Task { await model.reload() }) }
            await letOthersRun()
            running.append(Task { await model.trash(key) })
            await letOthersRun()
            try? remove(path)
        }
        for task in running { await task.value }
        #expect(await log.finish() == [alreadyRemovedText])
        #expect(model.notice?.undo == nil)
        #expect(model.tasks[key] == nil)
        #expect(model.openTask == nil)
        #expect(!board.names(in: "home").contains("t1.md"))
        #expect(trash.items.map(\.lastPathComponent) == ["t3.md"])
    }

    private enum OtherMessage: CaseIterable {
        case agentRemovesTheOpenTask, trashFails
    }

    private enum Leaving: CaseIterable {
        case time, close, undo
    }

    private func cause(_ message: OtherMessage, in model: BoardModel) async throws {
        switch message {
        case .agentRemovesTheOpenTask:
            model.openTask = second
            try remove("home/t2.md")
            await model.reload()
            #expect(model.openTask == nil)
        case .trashFails:
            trash.refuse(.all)
            await model.trash(third)
            trash.refuse(.nothing)
            #expect(model.tasks[third] != nil)
        }
    }

    private func expect(_ message: OtherMessage, in model: BoardModel) {
        switch message {
        case .agentRemovesTheOpenTask: #expect(model.notice?.text == removedSecondText)
        case .trashFails: #expect(model.notice?.text.hasPrefix(failedTrashText) == true)
        }
        #expect(model.notice?.undo == nil)
    }

    @Test("T07-39 T07-45 A message without Undo waits until the notice with Undo goes away, and then has its own time",
          arguments: OtherMessage.allCases, Leaving.allCases)
    private func messageWaitsForTheUndoNotice(_ message: OtherMessage, _ leaving: Leaving) async throws {
        let model = try await started()
        let undo = try await moveToTrash(key, in: model)
        let first = try #require(model.notice)
        let timer = NoticeTimer()
        timer.show(first, in: model, isVoiceOverOn: leaving == .close)
        await timer.settle()
        try await cause(message, in: model)
        #expect(model.notice?.id == first.id)

        switch leaving {
        case .time:
            #expect(timer.waits == [.seconds(6)])
            try await timer.finishAll()
        case .close:
            try await timer.finishAll()
            #expect(model.notice?.id == first.id)
            model.closeNotice(first)
        case .undo:
            model.closeNotice(first)
            await undo()
            #expect(model.tasks[key]?.title == "Task t1")
            #expect(model.openTask == key)
        }
        expect(message, in: model)

        let next = try #require(model.notice)
        let count = timer.waits.count
        timer.show(next, in: model, isVoiceOverOn: leaving == .close)
        try await timer.wait { timer.waits.count > count }
        #expect(timer.waits.last == .seconds(6))
        try await timer.finishAll()
        #expect(model.notice == nil)
    }

    @Test("T07-39 Only the last message that waits shows after the notice with Undo",
          arguments: [OtherMessage.allCases, OtherMessage.allCases.reversed()])
    private func onlyTheLastMessageShows(_ messages: [OtherMessage]) async throws {
        let model = try await started()
        _ = try await moveToTrash(key, in: model)
        let first = try #require(model.notice)
        for message in messages { try await cause(message, in: model) }
        #expect(model.notice?.id == first.id)
        model.closeNotice(first)
        expect(try #require(messages.last), in: model)
        model.closeNotice(try #require(model.notice))
        #expect(model.notice == nil)
    }

    @Test("T07-39 A new notice with Undo replaces the old one at once, also when a message waits")
    func newUndoNoticeReplacesTheOldOne() async throws {
        let model = try await started()
        _ = try await moveToTrash(key, in: model)
        let first = try #require(model.notice)
        try await cause(.trashFails, in: model)
        #expect(model.notice?.id == first.id)
        let undo = try await moveToTrash(second, in: model)
        #expect(model.notice?.id != first.id)
        await undo()
        #expect(model.tasks[second] != nil)
        #expect(model.tasks[key] == nil)
        expect(.trashFails, in: model)
    }

    private enum OldMessage: CaseIterable {
        case trashFails, saveFails, fileRemoved
    }

    @Test("T07-43 A message that waits goes away when the same Task goes to the Trash or comes back",
          arguments: OldMessage.allCases, [false, true])
    private func oldMessageOfTheSameTask(_ message: OldMessage, hasUndo: Bool) async throws {
        let model = try await started()
        _ = try await moveToTrash(key, in: model)
        let file = board.read("home/t2.md")
        switch message {
        case .trashFails:
            trash.refuse(.all)
            await model.trash(second)
            trash.refuse(.nothing)
        case .saveFails:
            board.setPermissions(0o444, of: "home/t2.md")
            model.edit(second) { $0.title = "Mine" }
            await model.trash(second)
            board.setPermissions(0o644, of: "home/t2.md")
        case .fileRemoved:
            model.openTask = second
            try remove("home/t2.md")
            await model.reload()
            board.write("home/t2.md", file)
            await model.reload()
        }
        try #require(model.tasks[second] != nil)
        let undo = try await moveToTrash(second, in: model)
        if hasUndo { await undo() } else { model.closeNotice(try #require(model.notice)) }
        #expect((model.tasks[second] != nil) == hasUndo)
        #expect(model.notice?.text == nil)
    }

    private func expectOpenOrTold(_ model: BoardModel) {
        let isOpen = model.openTask == key && model.tasks[key] != nil
        let text = model.notice?.text ?? ""
        let isTold = text.hasPrefix("The file of the task is back, but ") && text.hasSuffix(" cannot be read.")
        #expect(isOpen || isTold)
    }

    @Test("T07-40 After Undo of a Task with a half-written file, the Task opens again or a message shows")
    func undoOfAHalfWrittenFile() async throws {
        let model = try await started()
        let half = "---\ntitle: Task t1\nsta"
        board.write(path, half)
        await model.reload()
        try #require(model.openTask == key && model.tasks[key] != nil)
        let undo = try await moveToTrash(key, in: model)
        model.closeNotice(try #require(model.notice))
        await undo()
        #expect(board.read(path) == half)
        #expect(trash.items.isEmpty)
        expectOpenOrTold(model)

        board.write(path, original)
        await model.reload()
        #expect(model.tasks[key]?.title == "Task t1")
    }

    @Test("T07-41 Only one message shows when the Project folder is gone")
    func trashWithoutTheProjectFolder() async throws {
        let model = try await started()
        let log = MessageLog(model)
        try remove("home")
        await model.trash(key)
        #expect(await log.finish() == [failedTrashText + "The Central Folder has no Project folder “home”."])
        #expect(model.notice?.undo == nil)
        #expect(model.openTask == nil)
        #expect(trash.items.isEmpty)
    }

    @Test("T07-41 Only one message shows when a file cannot go back to the folder", arguments: [false, true])
    func oneMessageAfterAFailedMoveBack(isLocked: Bool) async throws {
        let model = try await started(hasAttachments: true)
        let log = MessageLog(model)
        trash.refuse(.folders) { [board, path] in
            if isLocked { board.setPermissions(0o500, of: "home") } else { board.makeFolder(path) }
        }
        defer { board.setPermissions(0o755, of: "home") }
        await model.trash(key)
        #expect(await log.finish() == [failedTrashText + "“t1.md” is in the Trash. The app could not put it back."])
        #expect(model.openTask == nil)
        #expect(trash.items.map(\.lastPathComponent) == ["t1.md"])
    }

    @Test("T07-41 Only one message shows when an Agent removes the file, other saves fail and the board reloads often",
          arguments: [["t2"], ["t2", "t3"]])
    func oneMessageWithFailedSaves(_ others: [String]) async throws {
        for _ in 0..<30 {
            let board = TemporaryBoard()
            let model = try await makeModel(board, disk: TestTrash(board).disk)
            if others == ["t2"] { try FileManager.default.removeItem(at: board.root.appending(path: "home/t3.md")) }
            for id in ["t1"] + others { board.write("home/\(id).md", "---\ntitle: \(id)\nstatus: To Do\n---\n") }
            await model.reload()
            model.openTask = key
            let log = MessageLog(model)
            model.move(key, to: "To Do", before: nil)
            for id in others { board.setPermissions(0o444, of: "home/\(id).md") }
            try FileManager.default.removeItem(at: board.root.appending(path: path))
            let running = Task { await model.trash(key) }
            await Task.yield()
            let reloads = Task { while model.isMovingToTrash(key) { await model.reload() } }
            await running.value
            await reloads.value
            let texts = await log.finish()
            #expect(texts == [alreadyRemovedText])
            guard texts == [alreadyRemovedText] else { return }
        }
    }

    @Test("T07-42 After a refused trash the Task has its old place, also when a different Task was moved",
          arguments: [false, true])
    func placeAfterARefusedTrash(hasOrders: Bool) async throws {
        let model = try await started()
        if !hasOrders {
            for id in ["t1", "t2", "t3"] { board.write("home/\(id).md", "---\ntitle: \(id)\nstatus: To Do\n---\n") }
            await model.reload()
        }
        trash.refuse(.all)
        try await whileTrashIsBusy(with: { await model.trash(key) }) {
            model.move(third, to: "To Do", before: "t2")
            await letOthersRun()
        }
        #expect(model.columns(of: "home")[0].tasks.map(\.id) == ["t1", "t3", "t2"])
        await model.flush()
        #expect(model.saveError == nil)
        await model.reload()
        #expect(model.columns(of: "home")[0].tasks.map(\.id) == ["t1", "t3", "t2"])
    }

    @Test("T07-02 T07-42 Undo gives the old place, also when a different Task was moved during the trash",
          arguments: [false, true], [false, true])
    func placeAfterUndo(hasOrders: Bool, isSavedBeforeUndo: Bool) async throws {
        let model = try await started()
        if !hasOrders {
            for id in ["t1", "t2", "t3"] { board.write("home/\(id).md", "---\ntitle: \(id)\nstatus: To Do\n---\n") }
            await model.reload()
        }
        try await whileTrashIsBusy(with: { await model.trash(key) }) {
            model.move(third, to: "To Do", before: "t2")
            await letOthersRun()
        }
        #expect(model.columns(of: "home")[0].tasks.map(\.id) == ["t3", "t2"])
        if isSavedBeforeUndo { await model.flush() }
        try await undo(in: model)
        #expect(model.columns(of: "home")[0].tasks.map(\.id) == ["t1", "t3", "t2"])
        await model.flush()
        #expect(model.saveError == nil)
        await model.reload()
        #expect(model.columns(of: "home")[0].tasks.map(\.id) == ["t1", "t3", "t2"])
    }

    @Test("T07-42 After a failed trash the Task shows the Attachment that an Agent added during it",
          arguments: [false, true])
    func attachmentAfterAFailedTrash(isSaveError: Bool) async throws {
        let model = try await started()
        var running: [Task<Void, Never>] = []
        if isSaveError {
            model.edit(key) { $0.title = "Mine" }
            board.setPermissions(0o444, of: path)
            try await whileTrashIsBusy(with: { [disk = trash.disk, third] in _ = try? await disk.trash(third) }) {
                running.append(Task { await model.reload() })
                await letOthersRun()
                running.append(Task { await model.trash(key) })
                await letOthersRun()
                board.write("\(folder)/x.png", "x")
            }
        } else {
            trash.refuse(.all)
            try await whileTrashIsBusy(with: { await model.trash(key) }) {
                board.write("\(folder)/x.png", "x")
                running.append(Task { await model.reload() })
                await letOthersRun()
            }
        }
        for task in running { await task.value }
        #expect(model.notice?.undo == nil)
        #expect(model.tasks[key]?.title == (isSaveError ? "Mine" : "Task t1"))
        #expect(model.attachments[key]?.map(\.name) == ["x.png"])
        board.setPermissions(0o644, of: path)
    }

    private func removeOrders(in model: BoardModel) async {
        for id in ["t1", "t2", "t3"] { board.write("home/\(id).md", "---\ntitle: \(id)\nstatus: To Do\n---\n") }
        await model.reload()
    }

    @Test("T07-44 After a failed move back only the exact message shows, also when a different Task was moved",
          arguments: [false, true])
    func failedMoveBackAfterAMove(isLocked: Bool) async throws {
        let model = try await started(hasAttachments: true)
        await removeOrders(in: model)
        let log = MessageLog(model)
        trash.refuse(.folders) { [board, path] in
            if isLocked { board.setPermissions(0o500, of: "home") } else { board.makeFolder(path) }
        }
        defer { board.setPermissions(0o755, of: "home") }
        try await whileTrashIsBusy(with: { await model.trash(key) }) {
            model.move(third, to: "To Do", before: "t2")
            await letOthersRun()
        }
        #expect(model.openTask == nil)
        #expect(model.tasks[key] == nil)
        board.setPermissions(0o755, of: "home")
        await model.flush()
        await model.reload()
        #expect(model.saveError == nil)
        #expect(!model.hasUnsavedEdits)
        #expect(await log.finish() == [failedTrashText + "“t1.md” is in the Trash. The app could not put it back."])
        #expect(model.columns(of: "home")[0].tasks.map(\.id) == ["t3", "t2"])
        #expect(trash.items.map(\.lastPathComponent) == ["t1.md"])
    }

    @Test("T07-44 A Task in the Trash has no save error when the Project folder goes away directly after the trash")
    func projectGoesAwayAfterTheTrash() async throws {
        let model = try await started()
        await removeOrders(in: model)
        trash.afterMove { [root = board.root] in try? FileManager.default.removeItem(at: root.appending(path: "home")) }
        var flush: Task<Void, Never>?
        try await whileTrashIsBusy(with: { await model.trash(key) }) {
            model.edit(key) { $0.order = 1000 }
            #expect(model.hasUnsavedEdits)
            flush = Task { await model.flush() }
            await letOthersRun()
        }
        await flush?.value
        #expect(model.saveError == nil)
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        await model.reload()
        #expect(model.saveError == nil)
        #expect(!model.hasUnsavedEdits)
        #expect(model.tasks[key] == nil)
        #expect(model.openTask == nil)
        #expect(model.notice?.text == movedText)
    }

    @Test("T07-45 Only a message that waited has the title of the removed Task", arguments: [false, true])
    func titleOfTheRemovedTask(waits: Bool) async throws {
        let model = try await started()
        let undo = waits ? try await moveToTrash(key, in: model) : nil
        model.openTask = second
        try remove("home/t2.md")
        await model.reload()
        await undo?()
        #expect(model.openTask == (waits ? key : nil))
        #expect(model.notice?.text == (waits ? removedSecondText : removedText))
    }

    @Test("T07-46 After Undo of a closed Task that became half-written before the trash, it opens or a message shows")
    func undoOfAClosedHalfWrittenFile() async throws {
        let model = try await started()
        model.openTask = nil
        let half = "---\ntitle: Task t1\nsta"
        var running: [Task<Void, Never>] = []
        try await whileTrashIsBusy(with: { [disk = trash.disk, third] in _ = try? await disk.trash(third) }) {
            model.edit(second) { $0.title = "Mine" }
            board.write(path, half)
            running.append(Task { await model.reload() })
            await letOthersRun()
            running.append(Task { await model.trash(key) })
            await letOthersRun()
        }
        for task in running { await task.value }
        #expect(!board.names(in: "home").contains("t1.md"))
        try await undo(in: model)
        #expect(board.read(path) == half)
        expectOpenOrTold(model)
    }
}
