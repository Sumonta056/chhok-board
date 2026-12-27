@testable import ChhokBoardKit
import Foundation
import Synchronization
import Testing

private let rounds = 200
private let path = "home/t1.md"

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

private final class ScriptDuringASave: Sendable {
    private let hasWritten = Mutex(false)
    private let result = Mutex<Int32?>(nil)

    init(moving next: URL, to file: URL) throws {
        let folder = file.deletingLastPathComponent().path
        let start = try Self.time(folder)
        let end = ContinuousClock.now + .seconds(5)
        Thread.detachNewThread { [self] in
            while (try? Self.time(folder)) == start, !hasWritten.withLock({ $0 }), .now < end {}
            let code = rename(next.path, file.path)
            result.withLock { $0 = code }
        }
    }

    func finish() async throws {
        hasWritten.withLock { $0 = true }
        while result.withLock({ $0 }) == nil { try await Task.sleep(for: .milliseconds(1)) }
        try #require(result.withLock { $0 } == 0)
    }

    private static func time(_ folder: String) throws -> [Int] {
        var info = stat()
        guard stat(folder, &info) == 0 else { throw CocoaError(.fileReadUnknown) }
        return [info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec]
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

    @Test("T16-02 A script and the app together change the Description of one Task 200 times, and no version is lost")
    func sameField() async throws {
        let model = try await start(history: GitHistory(root: board.root))
        let reader = FileReader(file)
        defer { reader.stop() }
        var replaced: [Int] = []
        for number in 1...rounds / 2 {
            model.edit(key) { $0.description = "Mine \(number).\n" }
            try runScript(number)
            await model.flush()
            let conflict = try #require(model.conflicts[key])
            try #require(conflict.fields == [.description])
            try #require(conflict.mine.description == "Mine \(number).\n")
            try #require(conflict.theirs.description == "Script \(number).\n")
            try #require(board.read(path) == text(title: "Mine 0.", "Script \(number)."))

            let side = number.isMultiple(of: 2) ? Side.mine : .theirs
            await model.resolve(key, choosing: [.description: side])
            try #require(model.conflicts.isEmpty)
            try #require(model.actionError == nil)
            try #require(board.read(path) == text(title: "Mine 0.", "\(side == .mine ? "Mine" : "Script") \(number)."))
            if side == .mine { replaced.append(number) }
        }
        let result = reader.stop()
        #expect(result.reads > 0)
        #expect(result.problems == [])

        await model.finishWork()
        #expect(!model.hasUnkeptVersions)
        #expect(model.notice == nil)
        let history = Set(try git(board.root, "log", "-p", "--format=", "--", path).components(separatedBy: "\n"))
        #expect((1...rounds / 2).filter { !history.contains("+Mine \($0).") } == [], "Versions of the person are lost")
        #expect(replaced.filter { !history.contains("+Script \($0).") } == [], "Versions of the script are lost")
    }

    @Test("T16-02 A script writes 200 times while the app saves the same Task, and no version of the script is lost")
    func writesDuringSaves() async throws {
        let model = try await start()
        let reader = FileReader(file)
        defer { reader.stop() }
        let work = TemporaryBoard()
        let filler = String(repeating: "This line makes the Description longer.\n", count: 500)
        var lost: [Int] = []
        for number in 1...rounds {
            let title = "Mine \(number)."
            let last = try #require(model.tasks[key]).title
            let script = text(title: last, "\(filler)Script \(number).")
            work.write("next.md", script)
            model.edit(key) { $0.title = title }
            let write = try ScriptDuringASave(moving: work.root.appending(path: "next.md"), to: file)
            await model.flush()
            try await write.finish()
            let after = board.read(path)
            if after != script, after != text(title: title, "\(filler)Script \(number).") { lost.append(number) }
            try #require(model.saveError == nil)
            await model.reload()
        }
        let result = reader.stop()
        #expect(result.reads > 0)
        #expect(result.problems == [])
        #expect(lost == [], "The app wrote over \(lost.count) of \(rounds) versions of the script")
    }
}
