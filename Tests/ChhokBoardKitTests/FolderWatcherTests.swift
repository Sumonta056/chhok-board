import ChhokBoardKit
import Foundation
import Synchronization
import Testing

@Suite(.timeLimit(.minutes(2)))
struct FolderWatcherTests {
    @Test("T05-01 A save by a different program with a temporary file and a rename is reported in less than two seconds")
    func reportsASaveByADifferentProgram() async throws {
        let elsewhere = TemporaryBoard()
        let watched = try await WatchedBoard(files: ["home/a.md"])
        let fastest = try await watched.fastestReport { attempt in
            elsewhere.write("a.md.tmp", "Save \(attempt)")
            let move = Process()
            move.executableURL = URL(filePath: "/bin/mv")
            move.arguments = [
                "-f",
                elsewhere.root.appending(path: "a.md.tmp").path,
                watched.board.root.appending(path: "home/a.md").path,
            ]
            try move.run()
            move.waitUntilExit()
            #expect(move.terminationStatus == 0)
            #expect(watched.board.read("home/a.md") == "Save \(attempt)")
        }
        #expect(fastest < .seconds(2))
    }

    @Test("T05-01 An atomic save is reported in less than two seconds")
    func reportsAnAtomicSave() async throws {
        let watched = try await WatchedBoard(files: ["home/a.md"])
        let fastest = try await watched.fastestReport { attempt in
            watched.board.write("home/a.md", "Save \(attempt)")
        }
        #expect(fastest < .seconds(2))
    }

    @Test("T05-02 A new file, a removed file and a renamed file are each reported", arguments: FileChange.allCases)
    func reportsAFileChange(_ change: FileChange) async throws {
        let watched = try await WatchedBoard(files: ["home/a.md"])
        let before = watched.reports.count
        try change.make(in: watched.board.root.appending(path: "home"))
        #expect(try await watched.waits { $0.count > before })
    }

    @Test("T05-03 Many changes in one second give a report after the last change, and not one for each change")
    func joinsManyChanges() async throws {
        let changes = 100
        let watched = try await WatchedBoard(files: ["home/project.md"])
        let before = watched.reports.count
        for number in 1...changes {
            watched.board.write("home/t\(number).md", "Task \(number)")
            try await Task.sleep(for: .milliseconds(8))
        }
        #expect(try await watched.waits { $0.count > before && $0.last == changes + 1 })
        try await watched.settle()
        #expect(watched.reports.count - before < changes / 4)
    }

    @Test("T05-04 A change only inside .git is not reported")
    func ignoresGit() async throws {
        let watched = try await WatchedBoard(files: ["home/a.md", ".git/HEAD", ".git/refs/heads/main"])
        let before = watched.reports.count
        watched.board.write(".git/index", "index")
        watched.board.write(".git/HEAD", "ref: refs/heads/other")
        watched.board.write(".git/refs/heads/main", "1234")
        watched.board.write(".git/objects/ab/cdef", "object")
        try FileManager.default.removeItem(at: watched.board.root.appending(path: ".git/index"))
        #expect(try await !watched.waits(for: .seconds(3)) { $0.count > before })
        watched.board.write("home/a.md", "two")
        #expect(try await watched.waits { $0.count > before })
    }

    @Test("T05-19 A change to a Task is reported when .git changes at the same moment")
    func reportsATaskBetweenGitChanges() async throws {
        let watched = try await WatchedBoard(files: ["home/a.md", ".git/index"])
        let before = watched.reports.count
        for number in 1...40 {
            watched.board.write(".git/index", "index \(number)")
            if number == 20 {
                watched.board.write("home/a.md", "two")
            }
        }
        #expect(try await watched.waits { $0.count > before })
    }

    @Test(
        "T05-20 A name that only looks like .git is reported",
        arguments: [".gitignore", "home/.gitignore", "site.git/a.md", ".github/a.md"]
    )
    func reportsNamesSimilarToGit(_ path: String) async throws {
        let watched = try await WatchedBoard(files: ["home/a.md", path])
        let before = watched.reports.count
        watched.board.write(path, "two")
        #expect(try await watched.waits { $0.count > before })
    }

    @Test("T05-21 The same watch reports that the Central Folder is removed, comes back and changes")
    func reportsAReturnedFolder() async throws {
        let watched = try await WatchedBoard(files: ["home/a.md"])
        let first = watched.reports.count
        try FileManager.default.removeItem(at: watched.board.root)
        #expect(try await watched.waits { $0.count > first && $0.last == 0 })
        try await watched.settle()
        let second = watched.reports.count
        watched.board.write("home/a.md", "back")
        #expect(try await watched.waits { $0.count > second && $0.last == 1 })
        try await watched.settle()
        let third = watched.reports.count
        watched.board.write("home/a.md", "changed")
        #expect(try await watched.waits { $0.count > third })
    }

    @Test("T05-22 Many changes while the reader is busy leave one waiting report")
    func keepsOneWaitingReport() async throws {
        let watched = try await WatchedBoard(files: ["home/a.md"])
        let before = watched.reports.count
        watched.setBusy(true)
        watched.board.write("home/a.md", "two")
        #expect(try await watched.waits { $0.count == before + 1 })
        for number in 1...10 {
            watched.board.write("home/t\(number).md", "Task \(number)")
            try await Task.sleep(for: .milliseconds(100))
        }
        try await Task.sleep(for: .seconds(1.5))
        #expect(watched.reports.count == before + 1)
        watched.setBusy(false)
        #expect(try await watched.waits { $0.last == 11 })
        try await watched.settle()
        #expect(watched.reports.count == before + 2)
    }

    @Test("T05-23 A watch that ends while files change does not stop a second watch")
    func endsOneWatchOnly() async throws {
        let watched = try await WatchedBoard(files: ["home/a.md"])
        let root = watched.board.root
        for number in 1...30 {
            let reader = Task {
                for await _ in FolderWatcher.changes(in: root) {}
            }
            watched.board.write("home/a.md", "Before \(number)")
            try await Task.sleep(for: .milliseconds(10))
            watched.board.write("home/a.md", "During \(number)")
            reader.cancel()
            watched.board.write("home/a.md", "After \(number)")
            await reader.value
        }
        try await watched.settle()
        let before = watched.reports.count
        watched.board.write("home/a.md", "Last")
        #expect(try await watched.waits { $0.count > before })
    }

    @Test("T05-24 A Central Folder behind a symbolic link is watched, and its .git is ignored")
    func followsASymbolicLink() async throws {
        let elsewhere = TemporaryBoard()
        let watched = try await WatchedBoard(
            files: ["home/a.md", ".git/HEAD"], link: elsewhere.root.appending(path: "link")
        )
        try await watched.expectNoReport(of: ".git")
        withExtendedLifetime(elsewhere) {}
    }

    @Test(
        "T05-27 A change only inside a .git folder in a Project folder is not reported",
        arguments: ["home/.git", "home/attachments/t1/.git"]
    )
    func ignoresGitInAProject(_ folder: String) async throws {
        let watched = try await WatchedBoard(files: ["home/a.md", "\(folder)/HEAD"])
        try await watched.expectNoReport(of: folder)
    }

    enum FileChange: CaseIterable {
        case new, removed, renamed

        func make(in folder: URL) throws {
            let file = folder.appending(path: "a.md")
            let other = folder.appending(path: "b.md")
            switch self {
            case .new: try Data("new".utf8).write(to: other)
            case .removed: try FileManager.default.removeItem(at: file)
            case .renamed: try FileManager.default.moveItem(at: file, to: other)
            }
        }
    }
}

private final class WatchedBoard: Sendable {
    let board: TemporaryBoard
    private let log: ReportLog
    private let reader: Task<Void, Never>

    init(files: [String], link: URL? = nil) async throws {
        let board = TemporaryBoard()
        let log = ReportLog()
        for file in files {
            board.write(file, "one")
        }
        let home = board.root.appending(path: "home").path
        if let link {
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: board.root)
        }
        let stream = FolderWatcher.changes(in: link ?? board.root)
        reader = Task {
            for await _ in stream {
                let names = (try? FileManager.default.contentsOfDirectory(atPath: home)) ?? []
                log.add(names.count { $0.hasSuffix(".md") })
                while log.isBusy, !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(10))
                }
            }
        }
        self.board = board
        self.log = log
        try await settle()
    }

    deinit {
        reader.cancel()
    }

    var reports: [Int] { log.reports }

    func setBusy(_ isBusy: Bool) {
        log.setBusy(isBusy)
    }

    func expectNoReport(of gitFolder: String) async throws {
        let before = reports.count
        board.write("\(gitFolder)/HEAD", "ref: refs/heads/other")
        board.write("\(gitFolder)/objects/ab/cdef", "object")
        #expect(try await !waits(for: .seconds(2)) { $0.count > before }, "A change in \(gitFolder) was reported")
        board.write("home/a.md", "two")
        #expect(try await waits { $0.count > before }, "A change to a Task was not reported")
    }

    func settle() async throws {
        var count = reports.count
        while try await waits(for: .seconds(1), until: { $0.count > count }) {
            count = reports.count
        }
    }

    func waits(for limit: Duration = .seconds(15), until isDone: ([Int]) -> Bool) async throws -> Bool {
        let end = ContinuousClock.now + limit
        while ContinuousClock.now < end {
            if isDone(reports) { return true }
            try await Task.sleep(for: .milliseconds(20))
        }
        return isDone(reports)
    }

    func fastestReport(of save: (Int) throws -> Void) async throws -> Duration {
        var fastest = Duration.seconds(60)
        for attempt in 1...3 {
            let before = reports.count
            let start = ContinuousClock.now
            try save(attempt)
            #expect(try await waits { $0.count > before }, "Save \(attempt) was not reported")
            fastest = min(fastest, ContinuousClock.now - start)
            try await settle()
        }
        return fastest
    }
}

private final class ReportLog: Sendable {
    private let entries = Mutex<[Int]>([])
    private let busy = Mutex(false)

    var reports: [Int] { entries.withLock { $0 } }

    var isBusy: Bool { busy.withLock { $0 } }

    func setBusy(_ isBusy: Bool) {
        busy.withLock { $0 = isBusy }
    }

    func add(_ files: Int) {
        entries.withLock { $0.append(files) }
    }
}
