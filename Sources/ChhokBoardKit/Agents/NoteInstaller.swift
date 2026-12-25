import Foundation

public struct NoteInstaller: Sendable {
    private static let rounds = 10

    private let home: URL
    private let beforeReplace: @Sendable () -> Void

    public init(home: URL) {
        self.init(home: home, beforeReplace: {})
    }

    init(home: URL, beforeReplace: @escaping @Sendable () -> Void) {
        self.home = home
        self.beforeReplace = beforeReplace
    }

    public var globalFiles: [URL] {
        [".claude/CLAUDE.md", ".codex/AGENTS.md"].map { home.appending(path: $0) }
    }

    public func repositoryFiles(in folder: URL) -> [URL] {
        let files = ["AGENTS.md", "CLAUDE.md"].map { folder.appending(component: $0) }
        let existing = files.filter { (try? FileManager.default.attributesOfItem(atPath: $0.path)) != nil }
        return existing.isEmpty ? [files[0]] : existing
    }

    public func install(_ note: String, in file: URL) throws {
        try change(file) { NoteBlock.adding(note, to: $0) }
    }

    public func remove(from file: URL) throws {
        try change(file, NoteBlock.removing)
    }

    public func install(_ note: String, in file: URL, ifStateIs state: NoteState) throws {
        try change(file) { NoteBlock.state(of: note, in: $0) == state ? NoteBlock.adding(note, to: $0) : $0 }
    }

    public func remove(_ note: String, from file: URL, ifStateIs state: NoteState) throws {
        try change(file) { NoteBlock.state(of: note, in: $0) == state ? NoteBlock.removing(from: $0) : $0 }
    }

    public func isInstalled(in file: URL) -> Bool {
        text(of: file).map(NoteBlock.isPresent) ?? false
    }

    public func state(of note: String, in file: URL) -> NoteState {
        text(of: file).map { NoteBlock.state(of: note, in: $0) } ?? .missing
    }

    private func text(of file: URL) -> String? {
        guard let data = try? SafeFile.read(target(of: file)) else { return nil }
        return String(validating: data, as: UTF8.self)
    }

    private func change(_ file: URL, _ edit: (String) -> String) throws {
        for _ in 0..<Self.rounds {
            let target = try target(of: file)
            let old = try SafeFile.read(target)
            guard let text = String(validating: old ?? Data(), as: UTF8.self) else { throw DiskError.notUTF8 }
            let new = Data(edit(text).utf8)
            guard new != old ?? Data() else { return }
            if old == nil, globalFiles.contains(where: { $0.path == target.path }) {
                try FileManager.default.createDirectory(
                    at: target.deletingLastPathComponent(), withIntermediateDirectories: true
                )
            }
            let isDone = try SafeFile.replace(target, old, with: new) {
                beforeReplace()
                return try self.target(of: file) == target && SafeFile.read(target) == old
            }
            if isDone { return }
        }
        throw SafeFileError.keepsChanging
    }

    private func target(of file: URL) throws -> URL {
        guard let link = try? FileManager.default.destinationOfSymbolicLink(atPath: file.path) else { return file }
        guard let path = realpath(file.path, nil) else { throw SafeFileError.brokenLink(link) }
        defer { free(path) }
        return URL(filePath: String(cString: path))
    }
}
