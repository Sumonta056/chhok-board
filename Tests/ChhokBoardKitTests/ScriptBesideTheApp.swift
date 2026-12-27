import Foundation
import Synchronization
import Testing

@MainActor
final class ScriptBesideTheApp {
    private enum Moment { case newFile, time }

    private let file: URL
    private let work = TemporaryBoard()
    private var delay = Duration.milliseconds(1)
    private var rounds = 0
    private var before = 0
    private var after = 0

    init(_ file: URL) {
        self.file = file
    }

    func write(
        _ text: String, then second: String? = nil, during save: () async throws -> Void
    ) async throws -> (first: String, second: String?) {
        rounds += 1
        let moment = rounds.isMultiple(of: 2) ? Moment.time : .newFile
        work.write("next.md", text)
        if let second { work.write("second.md", second) }
        let original = try Data(contentsOf: file)
        let write = try ScriptWrite(
            work.root.appending(path: "next.md"), then: second.map { _ in work.root.appending(path: "second.md") },
            to: file, after: moment == .time ? delay : nil
        )
        while !write.isReady { await Task.yield() }
        write.start()
        let result: Result<Void, any Error>
        do {
            result = .success(try await save())
        } catch {
            result = .failure(error)
        }
        try await write.finish()
        try result.get()
        let replaced = work.read("next.md")
        let isBefore = Data(replaced.utf8) == original
        if moment == .time {
            if isBefore { before += 1 } else { after += 1 }
            delay = isBefore ? delay * 1.15 : max(delay / 1.15, .microseconds(10))
        }
        return (replaced, second.map { _ in work.read("second.md") })
    }

    func expectWritesAroundTheReplacement() {
        let least = rounds / 2 / 5
        #expect(
            before >= least && after >= least,
            "This test proves nothing: \(before) timed writes came before the write of the app, and \(after) came after it"
        )
    }
}

private final class ScriptWrite: Sendable {
    private struct State {
        var isReady = false
        var start: ContinuousClock.Instant?
        var isSaved = false
        var code: Int32?
    }

    private let state = Mutex(State())

    init(_ next: URL, then second: URL?, to file: URL, after delay: Duration?) throws {
        let folder = file.deletingLastPathComponent().path
        let time = try Self.identity(of: folder), firstFile = try Self.identity(of: next.path).last
        Thread.detachNewThread { [self] in
            state.withLock { $0.isReady = true }
            while !isTime(after: delay, folder, time) {}
            var isDone = renamex_np(next.path, file.path, UInt32(RENAME_SWAP)) == 0
            if isDone, let second {
                while (try? Self.identity(of: file.path).last) == firstFile, !state.withLock({ $0.isSaved }) {}
                isDone = renamex_np(second.path, file.path, UInt32(RENAME_SWAP)) == 0
            }
            state.withLock { $0.code = isDone ? 0 : errno }
        }
    }

    var isReady: Bool { state.withLock { $0.isReady } }

    func start() { state.withLock { $0.start = .now } }

    func finish() async throws {
        state.withLock { $0.isSaved = true }
        while state.withLock({ $0.code }) == nil { try await Task.sleep(for: .milliseconds(1)) }
        try #require(state.withLock { $0.code } == 0, "The file is not there when the script writes it")
    }

    private func isTime(after delay: Duration?, _ folder: String, _ time: [Int]) -> Bool {
        let (start, isSaved) = state.withLock { ($0.start, $0.isSaved) }
        if isSaved { return true }
        guard let start else { return false }
        if let delay { return .now >= start + delay }
        return (try? Self.identity(of: folder)) != time
    }

    private static func identity(of path: String) throws -> [Int] {
        var info = stat()
        guard stat(path, &info) == 0 else { throw CocoaError(.fileReadUnknown) }
        return [info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec, Int(info.st_ino)]
    }
}
