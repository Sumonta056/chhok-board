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
        let skipped = try innerRepositories()
        let paths = skipped.isEmpty ? [] : ["--", "."] + skipped.map { ":(exclude,literal)\($0)" }
        try run(["add", "-A"] + paths)
        if try run(["diff", "--cached", "--quiet"], accepting: [0, 1]).code == 1 {
            try run(["commit", "-q", "-m", message])
        }
        guard skipped.isEmpty else {
            let names = skipped.map { "“\($0)”" }.joined(separator: ", ")
            throw GitError.failed("The history does not have the changes in \(names), because it is a git repository itself.")
        }
    }

    public func record(_ text: String, at path: String, message: String) throws {
        try prepare()
        let blob = try run(["hash-object", "-w", "--stdin"], input: Data(text.utf8)).line
        let parent = try object("HEAD")
        if let parent, try object("\(parent):\(path)") == blob { return }

        let folder = FileManager.default.temporaryDirectory.appending(path: "ChhokBoard-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            throw GitError.failed(error.localizedDescription)
        }
        defer { try? FileManager.default.removeItem(at: folder) }
        let index = folder.appending(path: "index").path

        if let parent { try run(["read-tree", parent], index: index) }
        try run(["update-index", "--add", "--cacheinfo", "100644,\(blob),\(path)"], index: index)
        let tree = try run(["write-tree"], index: index).line
        let parents = parent.map { ["-p", $0] } ?? []
        let commit = try run(["commit-tree"] + parents + ["-m", message, tree]).line
        try run(["update-ref", "HEAD", commit, parent ?? ""])
    }

    private func prepare() throws {
        if !hasGit { try findDeveloperTools() }
        hasGit = true
        if !FileManager.default.fileExists(atPath: root.appending(path: ".git").path) {
            try run(["init", "-q"])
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

    private func innerRepositories() throws -> [String] {
        let found = foldersWithGit()
        guard !found.isEmpty else { return [] }
        let outer = Set(found.filter { path in !found.contains { path.hasPrefix($0 + "/") } })
        let input = Data(outer.map { $0 + "\0" }.joined().utf8)
        let ignored = try run(["check-ignore", "-z", "--stdin"], input: input, accepting: [0, 1])
        return outer.subtracting(ignored.text.split(separator: "\0").map(String.init)).sorted()
    }

    private func foldersWithGit() -> [String] {
        let base = FolderWatcher.realPath(of: root)
        var start = [strdup(base), nil]
        defer { free(start[0]) }
        guard let tree = fts_open(&start, FTS_PHYSICAL | FTS_NOCHDIR | FTS_NOSTAT, nil) else { return [] }
        defer { fts_close(tree) }
        var found: [String] = []
        while let entry = fts_read(tree) {
            guard entry.pointee.fts_namelen == 4, entry.pointee.fts_info != FTS_DP else { continue }
            let path = String(cString: entry.pointee.fts_path)
            guard path.hasSuffix("/.git") else { continue }
            fts_set(tree, entry, FTS_SKIP)
            let folder = path.dropFirst(base.count + 1).dropLast("/.git".count)
            let isFile = entry.pointee.fts_info != FTS_D
            if entry.pointee.fts_level > 1, isFile || FileManager.default.fileExists(atPath: path + "/HEAD") {
                found.append(String(folder))
            }
        }
        return found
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
