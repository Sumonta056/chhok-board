@testable import ChhokBoardKit
import Foundation
import Synchronization
import Testing

private let rounds = 200
private let path = "home/t1.md"
private let filler = String(repeating: "This line makes the text longer.\n", count: 300)

private func text(title: String, _ description: String) -> String {
    "---\ntitle: \(title)\nstatus: To Do\nowner: script\norder: 1000\n---\n\n\(description)\n"
}

private final class FileReader: Sendable {
    private let file: URL
    private let state = Mutex((isStopped: false, reads: 0, problems: [String]()))

    init(_ file: URL) {
        self.file = file
        Thread.detachNewThread { [self] in
            while !state.withLock({ $0.isStopped }) {
                let problem: String?
                do {
                    let data = try Data(contentsOf: self.file)
                    let text = try #require(String(validating: data, as: UTF8.self))
                    let task = try TaskFile.decode(text, id: "t1", defaultStatus: "None")
                    problem = task.status == "To Do" && text.contains("\nowner: script\n") && text.hasSuffix("\n") ? nil : text
                } catch {
                    problem = "\(error)"
                }
                state.withLock {
                    $0.reads += 1
                    if let problem { $0.problems.append(problem) }
                }
                usleep(500)
            }
        }
    }

    @discardableResult
    func stop() -> (reads: Int, problems: [String]) {
        state.withLock {
            $0.isStopped = true
            return ($0.reads, $0.problems)
        }
    }
}

@MainActor
@Suite(.serialized, .mainActorLimit, .timeLimit(.minutes(10))) struct ScriptAndAppTests {
    private let board = TemporaryBoard()
    private let key = TaskKey(project: "home", id: "t1")

    private var file: URL { board.root.appending(path: path) }

    private func start(history: GitHistory? = nil) async throws -> BoardModel {
        board.write("home/project.md", "---\nname: Home\n---\n")
        board.write(path, text(title: "Mine 0.", "Script 0."))
        let never = HistoryTimes(quiet: .seconds(3600), longest: .seconds(3600))
        let model = BoardModel(
            disk: BoardDisk(root: board.root), saveDelay: .seconds(3600), history: history, historyTimes: never,
            changes: silentWatch
        )
        await model.start()
        try #require(model.problems.isEmpty)
        try #require(model.tasks.count == 1)
        return model
    }

    private func runScript(_ number: Int) throws {
        let script = Process()
        script.executableURL = URL(filePath: "/bin/sh")
        script.arguments = [
            "-c", #"sed -E "s/^(Script|Mine) .*/Script $2./" "$1" > "$1.tmp" && mv -f "$1.tmp" "$1""#,
            "script", file.path, "\(number)",
        ]
        try script.run()
        script.waitUntilExit()
        try #require(script.terminationStatus == 0)
        try #require(board.read(path).hasSuffix("\n\nScript \(number).\n"))
    }

    @Test("T16-02 A script and the app change different fields of one Task 200 times, and each change is in the file")
    func differentFields() async throws {
        let model = try await start()
        let reader = FileReader(file)
        defer { reader.stop() }
        for number in 1...rounds {
            model.edit(key) { $0.title = "Mine \(number)." }
            try runScript(number)
            await model.flush()
            try #require(board.read(path) == text(title: "Mine \(number).", "Script \(number)."))
            try #require(model.conflicts.isEmpty)
            try #require(!model.hasUnsavedEdits)
        }
        let result = reader.stop()
        #expect(result.reads > 0)
        #expect(result.problems == [])
        #expect(model.saveError == nil)
    }

    @Test("T16-02 A script and the app together write one Task 200 times with 25 conflicts, and no version is lost")
    func conflicts() async throws {
        let model = try await start(history: GitHistory(root: board.root))
        let reader = FileReader(file)
        defer { reader.stop() }
        var title = "Mine 0.", conflicted: [Int] = [], replaced: [Int] = []
        for number in 1...rounds / 2 {
            let isConflict = number.isMultiple(of: 4)
            if !isConflict { title = "Mine \(number)." }
            model.edit(key) {
                if isConflict { $0.description = "Mine \(number).\n" } else { $0.title = title }
            }
            try runScript(number)
            await model.flush()
            try #require(board.read(path) == text(title: title, "Script \(number)."))
            guard isConflict else {
                try #require(model.conflicts.isEmpty)
                continue
            }
            let conflict = try #require(model.conflicts[key])
            try #require(conflict.fields == [.description])
            try #require(conflict.mine.description == "Mine \(number).\n")
            try #require(conflict.theirs.description == "Script \(number).\n")

            let side = number.isMultiple(of: 8) ? Side.mine : .theirs
            await model.resolve(key, choosing: [.description: side])
            try #require(model.conflicts.isEmpty)
            try #require(model.actionError == nil)
            try #require(board.read(path) == text(title: title, "\(side == .mine ? "Mine" : "Script") \(number)."))
            conflicted.append(number)
            if side == .mine { replaced.append(number) }
        }
        let result = reader.stop()
        #expect(result.reads > 0)
        #expect(result.problems == [])
        try #require(conflicted.count == 25)

        await model.finishWork()
        #expect(!model.hasUnkeptVersions)
        #expect(model.notice == nil)
        let history = Set(try git(board.root, "log", "-p", "--format=", "--", path).components(separatedBy: "\n"))
        #expect(conflicted.filter { !history.contains("+Mine \($0).") } == [], "Versions of the person are lost")
        #expect(replaced.filter { !history.contains("+Script \($0).") } == [], "Versions of the script are lost")
    }

    @Test("T16-02 T16-13 A script writes 200 times while the app saves the same Task, and no version of the script is lost")
    func writesDuringSaves() async throws {
        let model = try await start()
        let reader = FileReader(file)
        defer { reader.stop() }
        let script = ScriptBesideTheApp(file)
        var lost: [Int] = []
        for number in 1...rounds {
            let last = try #require(model.tasks[key]).title, title = "Mine \(number)."
            let original = board.read(path)
            let next = text(title: last, "\(filler)Script \(number).")
            model.edit(key) { $0.title = title }
            let replaced = try await script.write(next) { await model.flush() }
            let merged = text(title: title, "\(filler)Script \(number).")
            if board.read(path) != (replaced.first == original ? merged : next) { lost.append(number) }
            try #require(model.saveError == nil)
            try #require(model.conflicts.isEmpty)
            await model.reload()
        }
        let result = reader.stop()
        #expect(result.reads > 0)
        #expect(result.problems == [])
        script.expectWritesAroundTheReplacement()
        #expect(lost.isEmpty, "The app wrote over \(lost.count) of \(rounds) versions of the script")
    }

    @Test("T16-14 A script writes 200 times while the app writes an answer, and each version is in the file or kept for the history")
    func writesDuringAnswers() async throws {
        let fake = FakeGit()
        fake.fail()
        let model = try await start(history: fake.history(of: board))
        let script = ScriptBesideTheApp(file)
        var lost: [Int] = []
        for number in 1...rounds {
            model.edit(key) { $0.description = "\(filler)Mine \(number).\n" }
            board.write(path, text(title: "Mine 0.", "\(filler)Script \(number)."))
            await model.flush()
            try #require(model.conflicts[key]?.fields == [.description])

            let next = text(title: "Mine 0.", "\(filler)Late \(number).")
            _ = try await script.write(next) { await model.resolve(key, choosing: [.description: .mine]) }
            let kept = model.unkeptVersions.map(\.text) + [board.read(path)]
            if !kept.contains(where: { $0.hasSuffix("\nLate \(number).\n") }) { lost.append(number) }
            try #require(model.actionError == nil)
            await model.reload()
            try #require(model.conflicts.isEmpty)
            model.unkeptVersions = []
        }
        script.expectWritesAroundTheReplacement()
        #expect(lost.isEmpty, "The app wrote over \(lost.count) of \(rounds) versions of the script")
    }

    @Test("T16-15 A script writes project.md 200 times while the app edits the Project, and both changes stay")
    func writesDuringProjectEdits() async throws {
        func project(_ color: StatusColor, _ owner: String) -> String {
            "---\nname: Home\nowner: \(owner)\nstatuses:\n  - To Do | \(color.rawValue)\n  - Done | green | closed\n---\n\n\(filler)"
        }
        let model = try await start()
        board.write("home/project.md", project(.blue, "script 0"))
        await model.reload()
        let script = ScriptBesideTheApp(board.root.appending(path: "home/project.md"))
        var lost: [Int] = []
        for number in 1...rounds {
            let last = try #require(model.projects.first?.status(named: "To Do")).color
            let color = last == .blue ? StatusColor.pink : .blue
            let original = board.read("home/project.md")
            let next = project(last, "script \(number)")
            let replaced = try await script.write(next) {
                try await model.editProject("home") { $0.setColor(color, for: "To Do") }
            }
            let expected = replaced.first == original ? project(color, "script \(number)") : next
            if board.read("home/project.md") != expected { lost.append(number) }
            await model.reload()
            try #require(model.problems.isEmpty)
        }
        script.expectWritesAroundTheReplacement()
        #expect(lost.isEmpty, "The app or the script lost a change in \(lost.count) of \(rounds) rounds")
    }

    @Test("T16-20 A script writes two times during one save, the second time directly after the app, and its last version stays")
    func writesTwiceDuringSaves() async throws {
        let model = try await start()
        let reader = FileReader(file)
        defer { reader.stop() }
        let script = ScriptBesideTheApp(file)
        var lost: [Int] = [], writesAfterTheApp = 0
        for number in 1...rounds {
            let last = try #require(model.tasks[key]).title, title = "Mine \(number)."
            let first = text(title: last, "\(filler)Script \(number).")
            let second = text(title: last, "\(filler)Late \(number).")
            model.edit(key) { $0.title = title }
            let replaced = try await script.write(first, then: second) { await model.flush() }
            if replaced.second != first { writesAfterTheApp += 1 }
            let isInConflict = model.conflicts[key]?.theirs.description == "\(filler)Late \(number).\n"
            let texts = [second, text(title: title, "\(filler)Late \(number).")]
            if !texts.contains(board.read(path)), !isInConflict { lost.append(number) }
            try #require(model.saveError == nil)
            await model.reload()
            model.conflicts = [:]
        }
        let result = reader.stop()
        #expect(result.reads > 0)
        #expect(result.problems == [])
        script.expectWritesAroundTheReplacement()
        #expect(
            writesAfterTheApp >= rounds / 5,
            "This test proves nothing: only \(writesAfterTheApp) second writes came directly after a write of the app"
        )
        #expect(lost.isEmpty, "The last version of the script is lost or mixed in \(lost.count) of \(rounds) rounds")
    }

    @Test("T16-21 A save keeps the permissions of the Task file", arguments: [0o600, 0o640, 0o644, 0o666, 0o700])
    func permissions(_ permissions: Int) async throws {
        let model = try await start()
        board.setPermissions(permissions, of: path)
        for number in 1...2 {
            model.edit(key) { $0.title = "Mine \(number)." }
            await model.flush()
            try #require(model.saveError == nil)
            try #require(board.read(path) == text(title: "Mine \(number).", "Script 0."))
            #expect(board.items()[path]?.permissions == permissions)
        }
    }
}
