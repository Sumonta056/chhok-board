@testable import ChhokBoardKit
import Foundation
import Synchronization
import Testing

private enum Obstacle: CaseIterable, Sendable { case innerRepository, lockFile, add }

private struct Reason: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let output: String
    let part: String
}

private let reasons = [
    Reason(testDescription: "short", output: "fatal: no git today", part: "fatal: no git today"),
    Reason(
        testDescription: "one readable sentence",
        output: "This Mac has no git. Install the Command Line Tools of Xcode to keep a history.",
        part: "This Mac has no git. Install the Command Line Tools of Xcode to keep a history."
    ),
    Reason(testDescription: "one long line", output: "fatal: " + String(repeating: "x", count: 200_000), part: "fatal: xxxxxxxxxx"),
    Reason(
        testDescription: "many lines",
        output: (1...3000).map { "warning: file \($0)\r\n" }.joined() + "fatal: the disk is full\n",
        part: "fatal: the disk is full"
    ),
    Reason(testDescription: "empty", output: "", part: "git"),
]

private let missingFileErrors = [
    "fatal: unable to stat 'home/t2.md.sb-86c8b704-00cW0F': No such file or directory",
    """
    error: open("home/t2.md.sb-86c8b704-00cW0F"): No such file or directory
    error: unable to index file 'home/t2.md.sb-86c8b704-00cW0F'
    fatal: adding files failed
    """,
]

private let changedFileError = """
error: short read while indexing home/t2.md
error: home/t2.md: failed to insert into database
error: unable to index file 'home/t2.md'
fatal: adding files failed
"""

private enum Message: String, Sendable {
    case plain = "The file of this task was removed"
    case other = "The task could not be restored"
    case undo = "Task moved to the Trash"

    var notice: Notice {
        self == .undo ? Notice(text: rawValue) {} : Notice(text: rawValue)
    }
}

private struct OpenMessages: Sendable, CustomTestStringConvertible {
    let before: [Message]
    var after: [Message] = []
    let first: Message
    let shown: Set<String>

    var testDescription: String { "\(before), git, \(after)" }

    init(_ before: [Message], then after: [Message] = [], first: Message, _ shown: [Message]) {
        self.before = before
        self.after = after
        self.first = first
        self.shown = Set(shown.map(\.rawValue))
    }
}

private let openMessages = [
    OpenMessages([.plain], first: .plain, [.plain]),
    OpenMessages([.undo, .plain], first: .undo, [.undo, .plain]),
    OpenMessages([.undo], then: [.plain], first: .undo, [.undo, .plain]),
    OpenMessages([.plain], then: [.other], first: .other, [.other]),
    OpenMessages([.plain], then: [.undo], first: .undo, [.undo]),
]

private final class ChangeCounter: Sendable {
    private let number = Mutex(0)

    var count: Int { number.withLock { $0 } }

    @Sendable func changes(in root: URL) -> AsyncStream<Void> {
        let source = FolderWatcher.changes(in: root)
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let reader = Task {
                for await _ in source {
                    number.withLock { $0 += 1 }
                    continuation.yield()
                }
            }
            continuation.onTermination = { _ in reader.cancel() }
        }
    }
}

@MainActor
@Suite(.serialized, .timeLimit(.minutes(3))) struct BoardModelHistoryTests {
    private let board = TemporaryBoard()
    private let fake = FakeGit()
    private let key = TaskKey(project: "home", id: "t1")
    private let never = HistoryTimes(quiet: .seconds(3600), longest: .seconds(3600))
    private let short = HistoryTimes(quiet: .milliseconds(300), longest: .seconds(3600))

    private func text(_ id: String = "t1", title: String? = nil, _ description: String = "", status: String = "To Do") -> String {
        "---\ntitle: \(title ?? "Task \(id)")\nstatus: \(status)\norder: 1000\n---\n\n\(description)\n"
    }

    private func writeBoard() {
        board.write("home/project.md", "---\nname: Home\n---\n")
        for id in ["t1", "t2", "t3"] { board.write("home/\(id).md", text(id)) }
    }

    private func start(
        _ times: HistoryTimes, changes: @escaping @Sendable (URL) -> AsyncStream<Void> = silentWatch
    ) async throws -> BoardModel {
        let model = BoardModel(
            disk: BoardDisk(root: board.root), saveDelay: .seconds(60), history: fake.history(of: board),
            historyTimes: times, changes: changes
        )
        await model.start()
        try #require(model.loadError == nil)
        try #require(model.tasks.count == 3)
        return model
    }

    private func startWithHistory(
        _ times: HistoryTimes, changes: @escaping @Sendable (URL) -> AsyncStream<Void> = silentWatch
    ) async throws -> BoardModel {
        writeBoard()
        try await GitHistory(root: board.root).commitAll("Before")
        return try await start(times, changes: changes)
    }

    private func waits(until isDone: () -> Bool) async throws -> Bool {
        let end = ContinuousClock.now + .seconds(30)
        while ContinuousClock.now < end {
            if isDone() { return true }
            try await Task.sleep(for: .milliseconds(50))
        }
        return isDone()
    }

    private func gitIsQuiet() async throws -> Bool {
        let end = ContinuousClock.now + .seconds(30)
        while ContinuousClock.now < end {
            let calls = fake.calls.count
            try await Task.sleep(for: .seconds(3))
            if fake.calls.count == calls { return true }
        }
        return false
    }

    private func messages() -> [String] {
        (try? git(board.root, "log", "--format=%s").components(separatedBy: "\n")) ?? []
    }

    private func content(_ path: String = "home/t1.md", in commit: String = "HEAD") -> String {
        (try? gitData(board.root, ["show", "\(commit):\(path)"])).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    private func versions(of id: String = "t1") -> [(commit: String, text: String)] {
        let path = "home/\(id).md"
        let log = (try? git(board.root, "log", "--format=%H", "--grep=^Keep your version of ", "--", path)) ?? ""
        return log.split(separator: "\n").map { (String($0), content(path, in: String($0))) }
    }

    private func allTexts(of id: String = "t1") throws -> String {
        try git(board.root, "log", "-p", "--format=", "--", "home/\(id).md")
    }

    private func makeConflict(
        in model: BoardModel, _ id: String = "t1", mine: String = "Mine", theirs: String = "Theirs"
    ) {
        model.edit(TaskKey(project: "home", id: id)) { $0.description = mine + "\n" }
        board.write("home/\(id).md", text(id, theirs))
    }

    @Test("T10-10 The app commits after 5 seconds without a change, and a model without a history starts no git")
    func defaults() async throws {
        #expect(HistoryTimes().quiet == .seconds(5))
        #expect(HistoryTimes().longest == .seconds(60))
        #expect(BoardModel(disk: BoardDisk(root: board.root)).history == nil)

        let model = try await makeModel(board)
        #expect(model.history == nil)
        makeConflict(in: model)
        await model.flush()
        try #require(model.conflicts[key]?.fields == [.description])
        #expect(!model.hasUnfinishedWork)
        await model.finishWork()
        #expect(board.names(in: "") == guideFiles + ["home"])
    }

    @Test("T10-10 Many edits of the person and of an Agent with short pauses make one commit with the last texts")
    func manyEdits() async throws {
        let times = HistoryTimes(quiet: .seconds(4), longest: .seconds(3600))
        let model = try await startWithHistory(times, changes: FolderWatcher.changes(in:))
        let end = ContinuousClock.now + .seconds(6)
        var number = 0
        while ContinuousClock.now < end {
            number += 1
            model.edit(key) { $0.title = "Mine \(number)" }
            await model.flush()
            board.write("home/t2.md", text("t2", "Agent \(number)"))
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(messages() == ["Before"], "The app commits while the files still change")

        #expect(try await waits { messages().count > 1 })
        #expect(messages() == ["Update board", "Before"])
        #expect(content().contains("title: Mine \(number)\n"))
        #expect(content("home/t2.md").contains("Agent \(number)\n"))
        #expect(model.notice == nil)
    }

    @Test("T10-10 A change of only an Agent is committed, and a later change makes a second commit")
    func changesOfAnAgent() async throws {
        let model = try await startWithHistory(short, changes: FolderWatcher.changes(in:))
        for number in 1...2 {
            board.write("home/t2.md", text("t2", "Agent \(number)"))
            #expect(try await waits { messages().count == number + 1 })
            #expect(content("home/t2.md").contains("Agent \(number)\n"))
        }
        #expect(messages() == ["Update board", "Update board", "Before"])
        #expect(model.notice == nil)
    }

    @Test("T10-10 A save and the end of the app make no commit before the time is over")
    func flushMakesNoCommit() async throws {
        writeBoard()
        let model = try await start(never, changes: FolderWatcher.changes(in:))
        model.edit(key) { $0.title = "Mine" }
        await model.flush()
        try await Task.sleep(for: .seconds(1))
        #expect(!model.hasUnfinishedWork)
        await model.finishWork()
        #expect(board.read("home/t1.md").contains("title: Mine\n"))
        #expect(fake.calls == [])
        #expect(board.names(in: "") == guideFiles + ["home"])
    }

    @Test("T10-10 Changes without a pause are committed after the longest time")
    func changesWithoutAPause() async throws {
        let times = HistoryTimes(quiet: .seconds(3600), longest: .seconds(2))
        let model = try await startWithHistory(times, changes: FolderWatcher.changes(in:))
        var number = 0
        let isCommitted = try await waits {
            number += 1
            board.write("home/t2.md", text("t2", "Agent \(number)"))
            return messages().count > 1
        }
        #expect(isCommitted, "The changes stop the history")
        #expect(messages().first == "Update board")
        #expect(content("home/t2.md").contains("Agent "))
        #expect(model.notice == nil)
    }

    @Test("T10-10 A change from before the start of the app is committed", arguments: [false, true])
    func changesBeforeTheStart(hasHistory: Bool) async throws {
        writeBoard()
        if hasHistory { try await GitHistory(root: board.root).commitAll("Before") }
        board.write("home/t2.md", text("t2", "Agent"))
        let model = try await start(short)
        #expect(try await waits { messages().first == "Update board" })
        #expect(messages() == (hasHistory ? ["Update board", "Before"] : ["Update board"]))
        #expect(content("home/t2.md").contains("Agent\n"))
        #expect(content().contains("title: Task t1\n"))
        #expect(model.notice == nil)
    }

    @Test("T10-10 A change during a commit is in the next commit")
    func changeDuringACommit() async throws {
        let model = try await startWithHistory(short, changes: FolderWatcher.changes(in:))
        fake.hold("commit")
        board.write("home/t2.md", text("t2", "First"))
        try #require(try await waits { fake.isHeld(at: "commit") })
        board.write("home/t2.md", text("t2", "Second"))
        #expect(try await waits { model.tasks[TaskKey(project: "home", id: "t2")]?.description == "Second\n" })
        try await Task.sleep(for: .seconds(1))
        try fake.release("commit")
        #expect(try await waits { content("home/t2.md").contains("Second\n") })
        #expect(messages() == ["Update board", "Update board", "Before"])
    }

    @Test("T10-10 A commit and a kept version start no reload and no new commit")
    func noCircle() async throws {
        let counter = ChangeCounter()
        let model = try await startWithHistory(short, changes: counter.changes)
        board.write("home/t2.md", text("t2", "Agent"))
        try #require(try await waits { messages().count == 2 })
        makeConflict(in: model)
        await model.flush()
        await model.finishWork()
        try #require(versions().count == 1)
        try await Task.sleep(for: .seconds(3))
        let calls = fake.calls.count, changes = counter.count, commits = messages()
        try await Task.sleep(for: .seconds(3))
        #expect(fake.calls.count == calls, "The history starts itself again")
        #expect(counter.count == changes, "The history starts a reload")
        #expect(messages() == commits)
    }

    @Test("T10-11 Both versions are in the history as soon as the conflict starts")
    func bothVersions() async throws {
        let model = try await startWithHistory(never)
        makeConflict(in: model)
        await model.flush()
        let conflict = try #require(model.conflicts[key])
        try #require(try await waits { !versions().isEmpty })

        #expect(messages() == ["Keep your version of Task t1", "Update board", "Before"])
        #expect(content() == conflict.mineText)
        #expect(content().contains("Mine\n") && !content().contains("Theirs"))
        #expect(content(in: "HEAD~1") == text("t1", "Theirs"))
        #expect(board.read("home/t1.md") == text("t1", "Theirs"))
        #expect(model.conflicts[key] == conflict)
        #expect(model.notice == nil)
    }

    @Test("T10-11 The first history of the board also has both versions")
    func conflictWithoutAHistory() async throws {
        writeBoard()
        let model = try await start(never)
        makeConflict(in: model)
        await model.flush()
        await model.finishWork()
        #expect(messages() == ["Keep your version of Task t1", "Update board"])
        #expect(content().contains("Mine\n"))
        #expect(content(in: "HEAD~1") == text("t1", "Theirs"))
    }

    @Test("T10-11 A second conflict in the same field and a conflict in a second field are also in the history",
          arguments: [false, true])
    func moreConflicts(whileGitIsBusy: Bool) async throws {
        let model = try await startWithHistory(never)
        if whileGitIsBusy { fake.hold("add") }
        for number in 1...2 {
            await model.resolve(key, choosing: [.description: .theirs])
            makeConflict(in: model, mine: "Mine \(number)", theirs: "Theirs \(number)")
            await model.flush()
            if !whileGitIsBusy { await model.finishWork() }
        }
        model.edit(key) { $0.title = "My title" }
        board.write("home/t1.md", text("t1", title: "Their title", "Theirs 2"))
        await model.flush()
        if whileGitIsBusy { try fake.release("add") }
        await model.finishWork()

        let conflict = try #require(model.conflicts[key])
        #expect(conflict.fields == [.title, .description])
        let versions = versions()
        try #require(versions.count == 3)
        #expect(versions[0].text == conflict.mineText)
        #expect(versions[0].text.contains("title: My title\n") && versions[0].text.contains("Mine 2\n"))
        #expect(versions[1].text.contains("Mine 2\n"))
        #expect(versions[2].text.contains("Mine 1\n"))
        #expect(messages().first == "Keep your version of My title")
        let all = try allTexts()
        #expect(all.contains("Their title") && all.contains("Theirs 2"))
        if !whileGitIsBusy { #expect(all.contains("Theirs 1")) }
    }

    @Test("T10-11 Conflicts in two Tasks at the same time are both in the history")
    func twoTasks() async throws {
        let model = try await startWithHistory(never)
        for id in ["t1", "t2"] { makeConflict(in: model, id, mine: "Mine \(id)", theirs: "Theirs \(id)") }
        await model.flush()
        await model.finishWork()
        for id in ["t1", "t2"] {
            #expect(versions(of: id).map(\.text) == [model.conflicts[TaskKey(project: "home", id: id)]?.mineText])
            #expect(versions(of: id).first?.text.contains("Mine \(id)\n") == true)
            #expect(try allTexts(of: id).contains("Theirs \(id)"))
        }
    }

    @Test("T10-11 The message has the title of the Task on one line", arguments: [
        ("-rf --all", "-rf --all"), ("\"Quotes\" 'and' $(id) `id` \\", "\"Quotes\" 'and' $(id) `id` \\"),
        ("# কাজের তালিকা 📌 %s", "# কাজের তালিকা 📌 %s"), ("First\nSecond\r\n\nThird", "First Second Third"),
    ])
    func messageWithTheTitle(_ title: String, _ shown: String) async throws {
        let model = try await startWithHistory(never)
        model.edit(key) { $0.title = title }
        makeConflict(in: model)
        await model.flush()
        try #require(model.conflicts[key]?.fields == [.description])
        await model.finishWork()
        #expect(try git(board.root, "log", "-1", "--format=%B") == "Keep your version of \(shown)\n")
        #expect(content().contains("Mine\n"))
    }

    @Test("T10-11 A rename of the Status makes no new version, and the next version has the new name")
    func renameAfterAConflict() async throws {
        let model = try await startWithHistory(never)
        model.setStatus("Done", for: key)
        board.write("home/t1.md", text("t1", status: "In Progress"))
        await model.flush()
        await model.finishWork()
        #expect(versions().map(\.text) == [model.conflicts[key]?.mineText])
        #expect(versions().first?.text.contains("status: Done\n") == true)

        try await model.renameStatus("Done", to: "Finished", in: "home")
        await model.finishWork()
        #expect(versions().count == 1)
        #expect(model.conflicts[key]?.mineText.contains("status: Finished\n") == true)

        model.edit(key) { $0.description = "Mine\n" }
        board.write("home/t1.md", text("t1", "Theirs", status: "In Progress"))
        await model.flush()
        await model.finishWork()
        #expect(versions().count == 2)
        #expect(versions().first?.text == model.conflicts[key]?.mineText)
        #expect(versions().first?.text.contains("status: Finished\n") == true)
        #expect(versions().first?.text.contains("Mine\n") == true)
    }

    @Test("T10-11 The version of the person is in the history when the commit of the files gives an error",
          arguments: Obstacle.allCases)
    fileprivate func commitFails(_ obstacle: Obstacle) async throws {
        writeBoard()
        let folder = "home/attachments/t1/repo"
        if obstacle == .innerRepository {
            board.write("\(folder)/a.txt", "one")
            try git(board.root.appending(path: folder), "init", "-q")
        }
        _ = try? await GitHistory(root: board.root).commitAll("Before")
        switch obstacle {
        case .innerRepository: break
        case .lockFile: board.write(".git/index.lock", "")
        case .add: fake.fail("add")
        }
        let model = try await start(never)
        makeConflict(in: model)
        await model.flush()
        await model.finishWork()

        #expect(versions().map(\.text) == [model.conflicts[key]?.mineText])
        #expect(versions().first?.text.contains("Mine\n") == true)
        #expect(board.read("home/t1.md") == text("t1", "Theirs"))
        let notice = try #require(model.notice).text
        if obstacle == .innerRepository { #expect(notice.contains(folder)) }
    }

    @Test("T10-18 The version of the person is in the history after a quit during a conflict and a new start",
          arguments: [false, true])
    func restart(hasFlush: Bool) async throws {
        var first: BoardModel? = try await startWithHistory(never)
        let running = try #require(first)
        makeConflict(in: running)
        if hasFlush { await running.flush() }
        await running.finishWork()
        #expect(!running.hasUnfinishedWork)
        #expect(versions().count == 1, "The app closes before the version is in the history")
        first = nil

        let model = try await start(short, changes: FolderWatcher.changes(in:))
        #expect(model.tasks[key]?.description == "Theirs\n")
        board.write("home/t2.md", text("t2", "Agent"))
        #expect(try await waits { content("home/t2.md").contains("Agent\n") })
        #expect(versions().count == 1)
        #expect(versions().first?.text.contains("Mine\n") == true)
        #expect(content() == text("t1", "Theirs"))
    }

    @Test("T10-18 The app has unfinished work until the version is in the history, and saves do not wait for git",
          arguments: ["add", "hash-object", "update-ref"])
    func finishWorkWaitsForTheVersion(_ command: String) async throws {
        let model = try await startWithHistory(never)
        fake.hold(command)
        makeConflict(in: model)
        await model.flush()
        try #require(try await waits { fake.isHeld(at: command) })
        #expect(model.hasUnfinishedWork)

        model.edit(TaskKey(project: "home", id: "t2")) { $0.title = "Saved" }
        await model.flush()
        #expect(board.read("home/t2.md").contains("title: Saved\n"))
        #expect(!model.hasUnsavedEdits)

        var isFinished = false
        let finish = Task {
            await model.finishWork()
            isFinished = true
        }
        try await Task.sleep(for: .milliseconds(300))
        #expect(!isFinished, "The app does not wait for the version")
        #expect(versions().isEmpty)
        try fake.release(command)
        await finish.value
        #expect(!model.hasUnfinishedWork)
        #expect(versions().map(\.text) == [model.conflicts[key]?.mineText])
    }

    @Test("T10-18 A commit without a conflict does not keep the app open when git does not answer")
    func quitDuringACommit() async throws {
        let model = try await startWithHistory(short, changes: FolderWatcher.changes(in:))
        fake.hold("add")
        board.write("home/t2.md", text("t2", "Agent"))
        try #require(try await waits { fake.isHeld(at: "add") })
        #expect(!model.hasUnfinishedWork)
        model.edit(key) { $0.title = "Mine" }
        await model.finishWork()
        #expect(board.read("home/t1.md").contains("title: Mine\n"))
        #expect(!model.hasUnfinishedWork)
        #expect(fake.calls.last == "add", "The app waits for git")
        try fake.release("add")
    }

    @Test("T10-08 An error of git shows one short notice in a session, and saves and commits still work",
          arguments: reasons)
    fileprivate func oneNotice(_ reason: Reason) async throws {
        let model = try await startWithHistory(short, changes: FolderWatcher.changes(in:))
        fake.fail(with: reason.output)
        board.write("home/t2.md", text("t2", "Agent 1"))
        try #require(try await waits { model.notice != nil })
        let notice = try #require(model.notice)
        #expect(notice.text.localizedCaseInsensitiveContains("history"))
        #expect(notice.text.contains(reason.part))
        #expect(notice.text.count <= 200)
        #expect(!notice.text.contains { $0.isNewline })
        #expect(notice.undo == nil)
        model.closeNotice(notice)

        let calls = fake.calls.count
        model.edit(key) { $0.title = "Mine" }
        await model.flush()
        #expect(board.read("home/t1.md").contains("title: Mine\n"))
        #expect(model.saveError == nil && model.actionError == nil && !model.hasUnsavedEdits)
        #expect(try await waits { fake.calls.count > calls }, "The app does not try again")
        makeConflict(in: model, "t3")
        await model.flush()
        await model.finishWork()
        #expect(model.conflicts.count == 1)
        #expect(model.hasUnfinishedWork)
        #expect(model.notice == nil, "The notice comes a second time")
        #expect(messages() == ["Before"])

        try fake.work()
        board.write("home/t2.md", text("t2", "Agent 2"))
        #expect(try await waits { messages().contains("Update board") && versions(of: "t3").count == 1 })
        #expect(try await waits { !model.hasUnfinishedWork })
        #expect(content().contains("title: Mine\n"))
        #expect(content("home/t2.md").contains("Agent 2\n"))
        #expect(model.notice == nil)
    }

    @Test("T10-08 The notice about git waits until the notice with Undo closes")
    func noticeWithUndo() async throws {
        let model = try await startWithHistory(never)
        let undo = Notice(text: "Task moved to the Trash") {}
        model.notice = undo
        fake.fail()
        makeConflict(in: model)
        await model.flush()
        await model.finishWork()
        #expect(model.notice?.id == undo.id)
        model.closeNotice(undo)
        #expect(model.notice?.text.contains("fatal: no git today") == true)
    }

    private func failToKeep(in model: BoardModel, _ command: String? = nil) async throws {
        fake.fail(command)
        makeConflict(in: model)
        await model.flush()
        try #require(model.conflicts[key]?.fields == [.description])
        #expect(try await waits { model.notice != nil })
        try #require(versions().isEmpty)
        #expect(model.hasUnfinishedWork, "The app forgets the version")
    }

    @Test("T10-46 A version that git could not keep is in the history after the next commit, one time",
          arguments: [nil, "hash-object", "update-ref"])
    func keepsTheVersionLater(_ command: String?) async throws {
        let model = try await startWithHistory(short, changes: FolderWatcher.changes(in:))
        try await failToKeep(in: model, command)
        let text = try #require(model.conflicts[key]).mineText
        #expect(try await gitIsQuiet(), "The app calls git again without a change")
        #expect(model.hasUnfinishedWork)

        try fake.work()
        for number in 1...3 {
            board.write("home/t2.md", self.text("t2", "Agent \(number)"))
            #expect(try await waits { content("home/t2.md").contains("Agent \(number)\n") })
            #expect(try await waits { !versions().isEmpty && !model.hasUnfinishedWork })
        }
        await model.finishWork()
        #expect(versions().map(\.text) == [text], "The version must be in the history one time")
        #expect(try allTexts().contains("Theirs"))
        #expect(content() == board.read("home/t1.md"))
    }

    @Test("T10-46 The end of the app tries again without a new change, and it does not wait when git still fails")
    func keepsTheVersionBeforeTheQuit() async throws {
        let model = try await startWithHistory(never)
        try await failToKeep(in: model)
        let calls = fake.calls.count
        await model.finishWork()
        #expect(fake.calls.count > calls, "The app does not try again")
        #expect(model.hasUnfinishedWork)

        try fake.work()
        await model.finishWork()
        #expect(!model.hasUnfinishedWork)
        #expect(versions().map(\.text) == [model.conflicts[key]?.mineText])
        await model.finishWork()
        #expect(versions().count == 1)
    }

    @Test("T10-46 All versions that git could not keep are in the history in their order")
    func keepsManyVersionsLater() async throws {
        let model = try await startWithHistory(never)
        try await failToKeep(in: model)
        await model.resolve(key, choosing: [.description: .theirs])
        makeConflict(in: model, mine: "Mine 2", theirs: "Theirs 2")
        makeConflict(in: model, "t2", mine: "Mine t2")
        await model.flush()
        await model.finishWork()
        #expect(model.hasUnfinishedWork)

        try fake.work()
        await model.finishWork()
        #expect(!model.hasUnfinishedWork)
        let texts = versions().map(\.text)
        try #require(texts.count == 2)
        #expect(texts[0].contains("Mine 2\n") && texts[1].contains("Mine\n"))
        #expect(versions(of: "t2").count == 1)
    }

    @Test("T10-46 The end of the app during the next try does not write the version two times")
    func quitDuringTheNextTry() async throws {
        let model = try await startWithHistory(short, changes: FolderWatcher.changes(in:))
        try await failToKeep(in: model)
        try fake.work()
        fake.hold("update-ref")
        board.write("home/t2.md", text("t2", "Agent"))
        try #require(try await waits { fake.isHeld(at: "update-ref") }, "The next commit does not try again")
        #expect(model.hasUnfinishedWork)
        let finish = Task { await model.finishWork() }
        try await Task.sleep(for: .milliseconds(300))
        try fake.release("update-ref")
        await finish.value
        #expect(!model.hasUnfinishedWork)
        #expect(versions().count == 1)
        board.write("home/t2.md", text("t2", "Agent again"))
        #expect(try await waits { content("home/t2.md").contains("Agent again\n") })
        #expect(versions().count == 1)
    }

    @Test("T10-47 A Central Folder that goes away shows no message about git, and a later error still shows one",
          arguments: [false, true])
    func centralFolderGoesAway(duringACommit: Bool) async throws {
        let elsewhere = TemporaryBoard()
        let model = try await startWithHistory(short, changes: FolderWatcher.changes(in:))
        if duringACommit {
            fake.hold("add")
            board.write("home/t2.md", text("t2", "Agent"))
            try #require(try await waits { fake.isHeld(at: "add") })
        }
        let away = elsewhere.root.appending(path: "away")
        try FileManager.default.moveItem(at: board.root, to: away)
        try #require(try await waits { model.loadError != nil })
        if duringACommit { try fake.release("add") }
        try await Task.sleep(for: .seconds(2))
        #expect(model.notice == nil)
        #expect(!FileManager.default.fileExists(atPath: board.root.path))

        try FileManager.default.moveItem(at: away, to: board.root)
        try #require(try await waits { model.loadError == nil })
        #expect(model.notice == nil)
        fake.fail()
        board.write("home/t2.md", text("t2", "Agent 2"))
        #expect(try await waits { model.notice != nil }, "The one message of the session is not available")
        #expect(model.notice?.text.contains("fatal: no git today") == true)
    }

    @Test("T10-47 An error of git after the folder goes away, and before the board knows it, shows no message")
    func centralFolderIsGoneBeforeTheReload() async throws {
        let elsewhere = TemporaryBoard()
        let model = try await startWithHistory(never)
        fake.hold("add")
        makeConflict(in: model)
        await model.flush()
        try #require(try await waits { fake.isHeld(at: "add") })
        let away = elsewhere.root.appending(path: "away")
        try FileManager.default.moveItem(at: board.root, to: away)
        try fake.release("add")
        await model.finishWork()
        #expect(model.notice == nil)
        #expect(model.hasUnfinishedWork)

        try FileManager.default.moveItem(at: away, to: board.root)
        await model.finishWork()
        #expect(!model.hasUnfinishedWork)
        #expect(versions().count == 1)
        #expect(model.notice == nil)
    }

    @Test("T10-48 The message about git shows after each open and each waiting message", arguments: openMessages)
    fileprivate func messagesBeforeGit(_ open: OpenMessages) async throws {
        let model = try await startWithHistory(never)
        for message in open.before { model.notice = message.notice }
        fake.fail()
        makeConflict(in: model)
        await model.flush()
        await model.finishWork()
        #expect(model.notice?.text == open.before.first?.rawValue, "The message about git replaces an open message")
        for message in open.after { model.notice = message.notice }

        var shown: [String] = []
        while let notice = model.notice, shown.count < 10 {
            shown.append(notice.text.contains("fatal: no git today") ? "git" : notice.text)
            model.closeNotice(notice)
        }
        #expect(shown.filter { $0 == "git" }.count == 1)
        #expect(shown.first == open.first.rawValue)
        #expect(Set(shown) == open.shown.union(["git"]))
        if open.after.isEmpty { #expect(shown.last == "git") }
    }

    @Test("T10-66 A temporary file that disappears while git reads the folder shows no message, and the next commit has all changes",
          arguments: missingFileErrors)
    func temporaryFileDisappears(_ error: String) async throws {
        let model = try await startWithHistory(short, changes: FolderWatcher.changes(in:))
        fake.failOnce("add", with: error)
        board.write("home/t1.md", text("t1", "Agent 1"))
        try #require(try await waits { fake.hasFailedOnce("add") })
        board.write("home/t2.md", text("t2", "Agent 2"))
        #expect(try await waits { content().contains("Agent 1\n") && content("home/t2.md").contains("Agent 2\n") })
        #expect(model.notice == nil)

        fake.fail("add", with: "fatal: the disk is full")
        board.write("home/t3.md", text("t3", "Agent 3"))
        #expect(try await waits { model.notice != nil }, "The one message of the session is not available")
        #expect(model.notice?.text.contains("fatal: the disk is full") == true)
    }

    @Test("T10-66 Both versions of a conflict are in the history when a temporary file disappears at its start",
          arguments: missingFileErrors)
    func temporaryFileDisappearsDuringAConflict(_ error: String) async throws {
        let model = try await startWithHistory(never)
        fake.failOnce("add", with: error)
        makeConflict(in: model)
        await model.flush()
        await model.finishWork()
        try #require(fake.hasFailedOnce("add"))
        #expect(model.notice == nil)
        #expect(!model.hasUnfinishedWork)
        #expect(versions().map(\.text) == [model.conflicts[key]?.mineText])
        #expect(try allTexts().contains("+Theirs"), "The version on disk is not in the history")
    }

    @Test("T10-66 The message shows when a file is missing again and again", arguments: missingFileErrors)
    func fileIsAlwaysMissing(_ error: String) async throws {
        let model = try await startWithHistory(short, changes: FolderWatcher.changes(in:))
        fake.fail("add", with: error)
        var number = 0
        #expect(try await waits {
            number += 1
            if number % 20 == 1 { board.write("home/t2.md", text("t2", "Agent \(number)")) }
            return model.notice != nil
        }, "The person does not know that there is no history")
        #expect(model.notice?.text.localizedCaseInsensitiveContains("history") == true)
        #expect(messages() == ["Before"])
        model.edit(key) { $0.title = "Mine" }
        await model.flush()
        #expect(board.read("home/t1.md").contains("title: Mine\n"))
    }

    @Test("T10-66 A different error of git shows its message the first time")
    func differentErrorOneTime() async throws {
        let model = try await startWithHistory(short, changes: FolderWatcher.changes(in:))
        fake.failOnce("add", with: "fatal: the disk is full")
        board.write("home/t2.md", text("t2", "Agent"))
        #expect(try await waits { model.notice != nil })
        #expect(model.notice?.text.contains("fatal: the disk is full") == true)
    }

    @Test("T10-70 Both versions of a conflict are in the history when a different file cannot be read, and one message names the file")
    func conflictWithAnUnreadableFile() async throws {
        let model = try await startWithHistory(never)
        let path = "home/attachments/t2/photo.png"
        board.write(path, "photo")
        board.setPermissions(0, of: path)
        makeConflict(in: model)
        await model.flush()
        await model.finishWork()
        #expect(!model.hasUnfinishedWork)
        #expect(versions().map(\.text) == [model.conflicts[key]?.mineText])
        #expect(try allTexts().contains("+Theirs"), "The version of the Agent is not in the history")
        #expect(model.notice?.text.contains(path) == true)
    }

    @Test("T10-71 During a merge of the person one message shows, a conflict keeps the version, and the next commit has all changes",
          arguments: OpenWork.allCases)
    func conflictDuringAMerge(_ work: OpenWork) async throws {
        writeBoard()
        try await GitHistory(root: board.root).commitAll("Before")
        try work.start(in: board.root, "home/t3.md") { text("t3", $0) }
        let model = try await start(short, changes: FolderWatcher.changes(in:))
        #expect(try await waits { model.notice != nil })
        let notice = try #require(model.notice)
        #expect(notice.text.localizedCaseInsensitiveContains(work.rawValue), "The message does not name the \(work)")
        #expect(notice.text.localizedCaseInsensitiveContains("history"))
        model.closeNotice(notice)

        makeConflict(in: model)
        await model.flush()
        try #require(model.conflicts[key]?.fields == [.description])
        await model.finishWork()
        #expect(!model.hasUnfinishedWork, "The app cannot close during the \(work)")
        #expect(model.notice == nil)
        #expect(try !git(board.root, "log", "-p", "--format=").contains("+<<<<<<<"))

        try work.abort(in: board.root)
        let onDisk = text("t1", work.abortRemovesNewChanges ? "" : "Theirs")
        #expect(board.read("home/t1.md") == onDisk)
        #expect(board.read("home/t3.md") == text("t3", "Ours"))
        board.write("home/t2.md", text("t2", "Agent"))
        #expect(try await waits { content("home/t2.md").contains("Agent\n") })
        #expect(content() == onDisk)
        #expect(content("home/t3.md") == text("t3", "Ours"))
        #expect(messages().contains("Ours"))
        for word in ["Mine", "Theirs"] { #expect(try keptTexts().contains("+\(word)\n"), "“\(word)” is lost") }
        #expect(model.notice == nil)
    }

    private func keptTexts() throws -> String {
        try git(board.root, "log", "--all", "-p", "--format=", "--", "home/t1.md", "home/t2.md") + "\n"
    }

    @Test("T10-74 Each saved text during a merge is in the history after the person stops the merge, and the message tells what a rebase removes",
          arguments: OpenWork.allCases)
    func editsDuringAMerge(_ work: OpenWork) async throws {
        writeBoard()
        try await GitHistory(root: board.root).commitAll("Before")
        try work.start(in: board.root, "home/t3.md") { text("t3", $0) }
        let head = try git(board.root, "rev-parse", "HEAD"), index = try git(board.root, "ls-files", "--stage")
        let model = try await start(short, changes: FolderWatcher.changes(in:))
        try #require(try await waits { model.notice != nil })
        let notice = try #require(model.notice)
        #expect(notice.text.contains("git \(work.rawValue) --abort"))
        #expect(!notice.text.contains("…"), "The message is cut: \(notice.text)")
        if work.abortRemovesNewChanges {
            for word in ["removes", "since", "from the disk", "keeps"] {
                #expect(notice.text.contains(word), "The message does not say “\(word)”: \(notice.text)")
            }
        } else {
            #expect(notice.text.contains("A \(work.rawValue) is open in the folder of the board. Finish it, or stop it with git \(work.rawValue) --abort."))
            #expect(!notice.text.contains("removes"))
        }
        model.closeNotice(notice)

        let other = TaskKey(project: "home", id: "t2")
        for number in 1...2 {
            model.edit(other) { $0.description = "Person \(number)\n" }
            await model.flush()
            board.write("home/t1.md", text("t1", "Agent \(number)"))
            try #require(try await waits {
                guard let all = try? keptTexts() else { return false }
                return all.contains("+Person \(number)\n") && all.contains("+Agent \(number)\n")
            }, "The history does not have the texts \(number)")
        }
        await model.finishWork()
        #expect(!model.hasUnfinishedWork)
        #expect(model.notice == nil)
        #expect(try git(board.root, "rev-parse", "HEAD") == head)
        #expect(try git(board.root, "ls-files", "--stage") == index)
        #expect(board.read("home/t3.md").contains("<<<<<<<"))

        try work.abort(in: board.root)
        #expect(board.read("home/t2.md").contains("Person 2\n") == !work.abortRemovesNewChanges)
        #expect(board.read("home/t1.md") == text("t1", work.abortRemovesNewChanges ? "" : "Agent 2"))
        board.write("home/t1.md", text("t1", "After"))
        #expect(try await waits { content().contains("After\n") }, "The normal commits do not continue")
        #expect(messages().first == "Update board")
        #expect(content("home/t2.md") == board.read("home/t2.md"))
        for number in 1...2 {
            for word in ["Person", "Agent"] { #expect(try keptTexts().contains("+\(word) \(number)\n"), "“\(word) \(number)” is lost") }
        }
        #expect(model.notice == nil)
    }

    @Test("T10-76 A file that changes while git reads it shows no message, and the next commit has all changes")
    func fileChangesDuringTheRead() async throws {
        let model = try await startWithHistory(short, changes: FolderWatcher.changes(in:))
        fake.failOnce("add", with: changedFileError)
        board.write("home/t1.md", text("t1", "Agent 1"))
        try #require(try await waits { fake.hasFailedOnce("add") })
        board.write("home/t2.md", text("t2", "Agent 2"))
        #expect(try await waits { content().contains("Agent 1\n") && content("home/t2.md").contains("Agent 2\n") })
        #expect(model.notice == nil)
    }

    @Test("T10-76 Both versions of a conflict are in the history when a file changes while git reads it")
    func fileChangesDuringAConflict() async throws {
        let model = try await startWithHistory(never)
        fake.failOnce("add", with: changedFileError)
        makeConflict(in: model)
        await model.flush()
        await model.finishWork()
        try #require(fake.hasFailedOnce("add"))
        #expect(model.notice == nil)
        #expect(!model.hasUnfinishedWork)
        #expect(versions().map(\.text) == [model.conflicts[key]?.mineText])
        #expect(try allTexts().contains("+Theirs"), "The version on disk is not in the history")
    }

    @Test("T10-76 The message shows when a file changes at each try")
    func fileAlwaysChanges() async throws {
        let model = try await startWithHistory(short, changes: FolderWatcher.changes(in:))
        fake.fail("add", with: changedFileError)
        board.write("home/t2.md", text("t2", "Agent"))
        #expect(try await waits { model.notice != nil })
        #expect(messages() == ["Before"])
    }

    @Test("T10-73 The versions of one Task stay in their order after an error of git", arguments: ["hash-object", "update-ref"])
    func orderAfterAnError(_ command: String) async throws {
        let model = try await startWithHistory(never)
        fake.fail()
        for number in 1...3 {
            makeConflict(in: model, mine: "Mine \(number)", theirs: "Theirs \(number)")
            await model.flush()
            try #require(model.conflicts[key]?.fields == [.description])
            if number < 3 { await model.resolve(key, choosing: [.description: .theirs]) }
        }
        await model.finishWork()
        try fake.work()
        fake.failOnce(command, with: "fatal: no git today")
        await model.finishWork()
        try #require(fake.hasFailedOnce(command))
        #expect(model.hasUnfinishedWork)
        await model.finishWork()
        #expect(!model.hasUnfinishedWork)
        let texts = versions().map(\.text)
        try #require(texts.count == 3)
        for (text, number) in zip(texts, [3, 2, 1]) { #expect(text.contains("Mine \(number)\n"), "The versions have a different order") }
    }

    @Test("T10-49 The app does not remove an old index.lock and shows one message, and the next commit after the lock has all changes")
    func lockOfAStoppedGit() async throws {
        let model = try await startWithHistory(short, changes: FolderWatcher.changes(in:))
        let lock = board.root.appending(path: ".git/index.lock")
        try Data("lock".utf8).write(to: lock)
        let old = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: lock.path)

        board.write("home/t1.md", text("t1", "Agent 1"))
        try #require(try await waits { model.notice != nil })
        let notice = try #require(model.notice)
        #expect(notice.text.localizedCaseInsensitiveContains("history") && notice.text.count <= 200)
        model.closeNotice(notice)
        let calls = fake.calls.count
        board.write("home/t2.md", text("t2", "Agent 2"))
        #expect(try await waits { fake.calls.count > calls })
        try await Task.sleep(for: .seconds(1))
        #expect(model.notice == nil, "The message comes a second time")
        #expect(messages() == ["Before"])
        #expect(board.read(".git/index.lock") == "lock")

        try FileManager.default.removeItem(at: lock)
        board.write("home/t3.md", text("t3", "Agent 3"))
        #expect(try await waits { messages().count > 1 })
        for number in 1...3 { #expect(content("home/t\(number).md").contains("Agent \(number)\n")) }
        #expect(messages() == ["Update board", "Before"])
        #expect(model.notice == nil)
    }
}
