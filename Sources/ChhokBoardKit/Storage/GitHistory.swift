import Foundation

public enum GitError: Error, Equatable, Sendable { case failed(String) }

extension GitError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .failed(let message): message
        }
    }
}

private enum GitSettings {
    static let flags = [
        "--git-dir=.git",
        "-c", "commit.gpgsign=false",
        "-c", "core.hooksPath=/dev/null",
        "-c", "core.excludesFile=/dev/null",
        "-c", "core.attributesFile=/dev/null",
        "-c", "user.name=Chhok Board",
        "-c", "user.email=chhok-board@localhost",
    ]

    static func environment(from environment: [String: String]) -> [String: String] {
        var result = environment.filter { !$0.key.hasPrefix("GIT_") }
        result["GIT_CONFIG_GLOBAL"] = "/dev/null"
        return result
    }
}

public actor GitHistory {
    private static let systemGit = "/usr/bin/git"
    private static let keptVersions = "refs/chhok-board/kept"
    private static let temporaryFiles = ":(exclude,glob)**/*.sb-????????-??????"
    private static let maximumTries = 4
    private static let passingErrors = ["No such file or directory", "short read while indexing"]

    private let root: URL
    private let git: URL
    private let environment: [String: String]
    private let queue = DispatchSerialQueue(label: "ChhokBoard.GitHistory")
    private var hasGit: Bool

    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    public init(
        root: URL, git: URL = URL(filePath: "/usr/bin/git"),
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.root = root
        self.git = git
        self.environment = GitSettings.environment(from: environment)
        hasGit = git.path != Self.systemGit
    }

    public func commitAll(_ message: String) throws {
        try prepare()
        let skipped = try skippedPlaces()
        if let work = try openWork() {
            try keepBoard(without: skipped.all, message: message)
            throw GitError.failed(Self.text(about: work))
        }
        try addAll(without: skipped.all)
        if try run(["diff", "--cached", "--quiet"], accepting: [0, 1]).code == 1 {
            try run(["commit", "-q", "-m", message])
        }
        if let message = skipped.message { throw GitError.failed(message) }
    }

    public func record(_ text: String, at path: String, message: String) throws {
        try record(Data(text.utf8), at: path, message: message)
    }

    func record(_ data: Data, at path: String, message: String) throws {
        try prepare()
        let blob = try run(["hash-object", "-w", "--stdin"], input: data).line
        let ref = try openWork() == nil ? "HEAD" : Self.keptVersions
        let last = try object(ref)
        let parent = try last ?? object("HEAD")
        if let parent, try object("\(parent):\(path)") == blob { return }

        try withTemporaryIndex { index in
            if let parent { try run(["read-tree", parent], index: index) }
            try run(["update-index", "--add", "--cacheinfo", "100644,\(blob),\(path)"], index: index)
            try commitTree(of: index, to: ref, after: last, parent: parent, message: message)
        }
    }

    private static func text(about work: String) -> String {
        work == "rebase"
            ? "A rebase is open. Finish it. git rebase --abort removes the changes since its start from the disk. The app keeps them in the history."
            : "A \(work) is open in the folder of the board. Finish it, or stop it with git \(work) --abort."
    }

    private func keepBoard(without skipped: [String], message: String) throws {
        let last = try object(Self.keptVersions)
        let parent = try last ?? object("HEAD")
        let realIndex = try gitFolder().appending(path: "index")
        try withTemporaryIndex { index in
            if (try? FileManager.default.copyItem(at: realIndex, to: URL(filePath: index))) == nil, let parent {
                try run(["read-tree", parent], index: index)
            }
            if !skipped.isEmpty {
                try run(["reset", "-q", "--"] + skipped.map { ":(literal)\($0)" }, index: index)
            }
            try addAll(without: skipped, index: index)
            try commitTree(of: index, to: Self.keptVersions, after: last, parent: parent, message: message)
        }
    }

    private func commitTree(of index: String, to ref: String, after last: String?, parent: String?, message: String) throws {
        let tree = try run(["write-tree"], index: index).line
        if let parent, try object("\(parent)^{tree}") == tree { return }
        let parents = parent.map { ["-p", $0] } ?? []
        let commit = try run(["commit-tree"] + parents + ["-m", message, tree]).line
        try run(["update-ref", ref, commit, last ?? ""])
    }

    private func withTemporaryIndex(_ work: (String) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ChhokBoard-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            throw GitError.failed(error.localizedDescription)
        }
        defer { try? FileManager.default.removeItem(at: folder) }
        try work(folder.appending(path: "index").path)
    }

    private func prepare() throws {
        if !hasGit { try findDeveloperTools() }
        hasGit = true
        guard isWithoutRepository else { return }
        if hasEmptyHead { try? FileManager.default.removeItem(at: root.appending(path: ".git/HEAD")) }
        try run(["init", "-q"])
    }

    private var hasEmptyHead: Bool {
        let head = root.appending(path: ".git/HEAD").path
        return (try? FileManager.default.attributesOfItem(atPath: head)[.size] as? Int) == 0
    }

    private var isWithoutRepository: Bool {
        let files = FileManager.default
        let folder = root.appending(path: ".git").path
        guard let type = try? files.attributesOfItem(atPath: folder)[.type] as? FileAttributeType else { return true }
        let isPartial = hasEmptyHead
            || ["HEAD", "objects", "refs"].contains { !files.fileExists(atPath: "\(folder)/\($0)") }
        guard type == .typeDirectory, isPartial else { return false }
        return !["objects", "refs", "packed-refs"].contains { name in
            var isFolder: ObjCBool = false
            guard files.fileExists(atPath: "\(folder)/\(name)", isDirectory: &isFolder) else { return false }
            guard isFolder.boolValue, let paths = files.enumerator(atPath: "\(folder)/\(name)") else { return true }
            while paths.nextObject() != nil {
                if paths.fileAttributes?[.type] as? FileAttributeType != .typeDirectory { return true }
            }
            return false
        }
    }

    private func gitFolder() throws -> URL {
        let folder = root.appending(path: ".git")
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue { return folder }
        return URL(filePath: try run(["rev-parse", "--absolute-git-dir"]).line)
    }

    private func openWork() throws -> String? {
        let files = FileManager.default
        let folder = try gitFolder().path
        let signs = [
            ("rebase-merge", "rebase"), ("rebase-apply", "rebase"), ("MERGE_HEAD", "merge"),
            ("CHERRY_PICK_HEAD", "cherry-pick"), ("REVERT_HEAD", "revert"),
        ]
        if let sign = signs.first(where: { files.fileExists(atPath: "\(folder)/\($0.0)") }) { return sign.1 }
        guard let steps = try? String(contentsOfFile: "\(folder)/sequencer/todo", encoding: .utf8) else { return nil }
        return steps.hasPrefix("revert") ? "revert" : "cherry-pick"
    }

    private func addAll(without skipped: [String], index: String? = nil) throws {
        let places = [".", Self.temporaryFiles] + skipped.map { ":(exclude,literal)\($0)" }
        for number in 1...Self.maximumTries {
            do {
                try run(["add", "-A", "--"] + places, index: index)
                return
            } catch GitError.failed(let message)
                where number < Self.maximumTries && Self.passingErrors.contains(where: message.contains) {
                Thread.sleep(forTimeInterval: 0.1)
            }
        }
    }

    private func findDeveloperTools() throws {
        let result = try ProgramResult(
            of: URL(filePath: "/usr/bin/xcode-select"), arguments: ["-p"], environment: environment
        )
        guard result.code == 0, FileManager.default.isExecutableFile(atPath: result.line + Self.systemGit) else {
            throw GitError.failed("This Mac has no git. Install the Command Line Tools of Xcode to keep a history.")
        }
    }

    private func object(_ name: String) throws -> String? {
        let result = try run(["rev-parse", "--verify", "--quiet", name], accepting: [0, 1])
        return result.code == 0 ? result.line : nil
    }

    private func skippedPlaces() throws -> SkippedPlaces {
        let found = findPlaces()
        guard !found.all.isEmpty else { return found }
        let input = Data(found.all.map { $0 + "\0" }.joined().utf8)
        let ignored = try run(["check-ignore", "-z", "--stdin"], input: input, accepting: [0, 1])
        return found.without(Set(ignored.text.split(separator: "\0").map(String.init)))
    }

    private func findPlaces() -> SkippedPlaces {
        let base = FolderWatcher.realPath(of: root)
        var start = [strdup(base), nil]
        defer { free(start[0]) }
        var found = SkippedPlaces()
        guard let tree = fts_open(&start, FTS_PHYSICAL | FTS_NOCHDIR | FTS_NOSTAT, nil) else { return found }
        defer { fts_close(tree) }
        while let entry = fts_read(tree) {
            let info = Int32(entry.pointee.fts_info), level = entry.pointee.fts_level
            guard info != FTS_DP, level > 0 else { continue }
            func path() -> String { String(String(cString: entry.pointee.fts_path).dropFirst(base.count + 1)) }
            if entry.pointee.fts_namelen == 4, path().split(separator: "/").last == ".git" {
                fts_set(tree, entry, FTS_SKIP)
                if level > 1, info != FTS_D || FileManager.default.fileExists(atPath: "\(base)/\(path())/HEAD") {
                    found.repositories.append(String(path().dropLast("/.git".count)))
                }
            } else if faccessat(AT_FDCWD, entry.pointee.fts_path, info == FTS_D ? R_OK | X_OK : R_OK, AT_SYMLINK_NOFOLLOW) != 0,
                      errno == EACCES || errno == EPERM {
                fts_set(tree, entry, FTS_SKIP)
                found.unreadable.append(path())
            }
        }
        return found.withoutInnerPlaces
    }

    @discardableResult
    private func run(
        _ arguments: [String], input: Data = Data(), index: String? = nil, accepting codes: Set<Int32> = [0]
    ) throws -> ProgramResult {
        var environment = environment
        environment["GIT_INDEX_FILE"] = index
        let result = try ProgramResult(
            of: git, arguments: ["-C", root.path] + GitSettings.flags + arguments, environment: environment, input: input
        )
        guard codes.contains(result.code) else {
            let message = String(decoding: result.errors, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw GitError.failed(message.isEmpty ? "git \(arguments[0]) stopped with code \(result.code)." : message)
        }
        return result
    }
}

private struct SkippedPlaces {
    var repositories: [String] = []
    var unreadable: [String] = []

    var all: [String] { repositories + unreadable }

    var withoutInnerPlaces: SkippedPlaces {
        without(Set(all.filter { path in repositories.contains { path.hasPrefix($0 + "/") } }))
    }

    var message: String? {
        let parts = [
            (repositories, "because it is a git repository itself"), (unreadable, "because the app cannot read it"),
        ].filter { !$0.0.isEmpty }.map { places, reason in
            "\(places.sorted().map { "“\($0)”" }.joined(separator: ", ")), \(reason)"
        }
        return parts.isEmpty ? nil : "The history does not have the changes in \(parts.joined(separator: ", and in "))."
    }

    func without(_ paths: Set<String>) -> SkippedPlaces {
        SkippedPlaces(
            repositories: repositories.filter { !paths.contains($0) }, unreadable: unreadable.filter { !paths.contains($0) }
        )
    }
}

private struct ProgramResult {
    let code: Int32
    let output: Data
    let errors: Data

    var text: String { String(decoding: output, as: UTF8.self) }
    var line: String { text.trimmingCharacters(in: .newlines) }

    init(of program: URL, arguments: [String], environment: [String: String], input: Data = Data()) throws {
        let process = Process()
        let pipes = (input: Pipe(), output: Pipe(), errors: Pipe())
        process.executableURL = program
        process.arguments = arguments
        process.environment = environment
        process.standardInput = pipes.input
        process.standardOutput = pipes.output
        process.standardError = pipes.errors
        do {
            try process.run()
        } catch {
            throw GitError.failed(error.localizedDescription)
        }
        (output, errors) = Self.exchange(
            input, to: pipes.input.fileHandleForWriting,
            from: pipes.output.fileHandleForReading, pipes.errors.fileHandleForReading
        )
        process.waitUntilExit()
        code = process.terminationReason == .exit ? process.terminationStatus : 128 + process.terminationStatus
    }

    private static func exchange(
        _ input: Data, to writer: FileHandle, from output: FileHandle, _ errors: FileHandle
    ) -> (Data, Data) {
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
        _ = fcntl(writer.fileDescriptor, F_SETFL, O_NONBLOCK)
        var places = [
            pollfd(fd: output.fileDescriptor, events: Int16(POLLIN), revents: 0),
            pollfd(fd: errors.fileDescriptor, events: Int16(POLLIN), revents: 0),
            pollfd(fd: writer.fileDescriptor, events: Int16(POLLOUT), revents: 0),
        ]
        var received = [Data(), Data()]
        var buffer = [UInt8](repeating: 0, count: 65_536)
        var rest = input[...]

        func closeWriterAtTheEnd() {
            guard rest.isEmpty, places[2].fd >= 0 else { return }
            places[2].fd = -1
            try? writer.close()
        }

        closeWriterAtTheEnd()
        while places.contains(where: { $0.fd >= 0 }) {
            guard poll(&places, nfds_t(places.count), -1) >= 0 else {
                if errno == EINTR { continue }
                break
            }
            for number in received.indices where places[number].fd >= 0 && places[number].revents != 0 {
                let count = read(places[number].fd, &buffer, buffer.count)
                if count > 0 {
                    received[number].append(contentsOf: buffer[..<count])
                } else if count == 0 || errno != EINTR {
                    places[number].fd = -1
                }
            }
            if places[2].fd >= 0, places[2].revents != 0 {
                let count = rest.withUnsafeBytes { write(places[2].fd, $0.baseAddress, $0.count) }
                if count >= 0 {
                    rest = rest.dropFirst(count)
                } else if errno != EINTR, errno != EAGAIN {
                    rest = Data()
                }
                closeWriterAtTheEnd()
            }
        }
        return (received[0], received[1])
    }
}
