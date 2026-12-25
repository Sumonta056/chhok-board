import Foundation

public struct NoteInstaller: Sendable {
    private let home: URL

    public init(home: URL) {
        self.home = home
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

    public func isInstalled(in file: URL) -> Bool {
        guard let data = try? SafeFile.read(target(of: file)) else { return false }
        return String(validating: data, as: UTF8.self).map(NoteBlock.isPresent) ?? false
    }

    private func change(_ file: URL, _ edit: (String) -> String) throws {
        let target = try target(of: file)
        let old = try SafeFile.read(target)
        guard let text = String(validating: old ?? Data(), as: UTF8.self) else { throw DiskError.notUTF8 }
        let new = Data(edit(text).utf8)
        guard new != old ?? Data() else { return }
        if old == nil {
            try FileManager.default.createDirectory(
                at: target.deletingLastPathComponent(), withIntermediateDirectories: true
            )
        }
        try SafeFile.write(new, to: target, isNew: old == nil)
    }

    private func target(of file: URL) throws -> URL {
        guard let link = try? FileManager.default.destinationOfSymbolicLink(atPath: file.path) else { return file }
        guard let path = realpath(file.path, nil) else { throw SafeFileError.brokenLink(link) }
        defer { free(path) }
        return URL(filePath: String(cString: path))
    }
}
