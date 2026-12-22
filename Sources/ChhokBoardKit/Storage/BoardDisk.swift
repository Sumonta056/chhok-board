import Foundation

public actor BoardDisk {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public func load() throws -> BoardSnapshot {
        try prepareRoot()
        var snapshot = BoardSnapshot()
        for folder in try DiskItem.list(root) where folder.type == .directory {
            read(folder, into: &snapshot)
        }
        snapshot.projects.sort {
            $0.name == $1.name ? isInFinderOrder($0.id, $1.id) : isInFinderOrder($0.name, $1.name)
        }
        snapshot.problems.sort { $0.path < $1.path }
        return snapshot
    }

    public func createProject(named name: String, icon: String, repository: String?) throws -> BoardProject {
        guard !name.allSatisfy(\.isWhitespace) else { throw DiskError.emptyProjectName }
        try prepareRoot()
        let id = try makeProjectFolder(for: name)
        let folder = root.appending(component: id)
        do {
            var project = BoardProject(id: id, name: name)
            project.icon = icon
            project.repository = repository
            let text = try ProjectFile.encode(project, over: nil)
            try Data(text.utf8).write(to: folder.appending(component: "project.md"), options: .atomic)
            return try ProjectFile.decode(text, id: id)
        } catch {
            rmdir(folder.path)
            throw error
        }
    }

    private func prepareRoot() throws {
        let files = FileManager.default
        var isFolder: ObjCBool = false
        if files.fileExists(atPath: root.path, isDirectory: &isFolder) {
            guard isFolder.boolValue else { throw DiskError.rootIsNotAFolder(root.path) }
        } else if (try? files.destinationOfSymbolicLink(atPath: root.path)) != nil {
            throw DiskError.rootIsABrokenLink(root.path)
        } else {
            try files.createDirectory(at: root, withIntermediateDirectories: true)
        }
    }

    private func makeProjectFolder(for name: String) throws -> String {
        var used = Set(try FileManager.default.contentsOfDirectory(atPath: root.path))
        while true {
            let folder = BoardProject.folderName(for: name, avoiding: used)
            do {
                try FileManager.default.createDirectory(
                    at: root.appending(component: folder), withIntermediateDirectories: false
                )
                return folder
            } catch CocoaError.fileWriteFileExists {
                used.insert(folder)
            }
        }
    }

    private func read(_ folder: DiskItem, into snapshot: inout BoardSnapshot) {
        let id = folder.name
        guard let items = snapshot.attempt(id, { try DiskItem.list(folder.url) }),
              let file = items.first(where: { $0.isMarkdownFile && $0.key == "project.md" }),
              let project = snapshot.attempt("\(id)/\(file.name)", { try ProjectFile.decode(file.text(), id: id) })
        else { return }
        snapshot.projects.append(project)

        let attachments = attachmentFolders(in: items, of: id, into: &snapshot)
        for item in items where item.isMarkdownFile && !["project.md", "agents.md", "claude.md"].contains(item.key) {
            let key = TaskKey(project: id, id: String(item.name.dropLast(3)))
            guard let task = snapshot.attempt("\(id)/\(item.name)", {
                try TaskFile.decode(item.text(), id: key.id, defaultStatus: project.statuses[0].name)
            }) else { continue }
            snapshot.tasks[key] = task

            guard let folder = attachments[key.id.lowercased()] else { continue }
            let path = "\(id)/\(folder.url.pathComponents.suffix(2).joined(separator: "/"))"
            snapshot.attachments[key] = snapshot.attempt(path) {
                try DiskItem.list(folder.url)
                    .filter { $0.type == .regular }
                    .map { Attachment(name: $0.name, url: $0.url) }
                    .sorted { isInFinderOrder($0.name, $1.name) }
            }
        }
    }

    private func attachmentFolders(
        in items: [DiskItem], of project: String, into snapshot: inout BoardSnapshot
    ) -> [String: DiskItem] {
        guard let parent = items.first(where: { $0.type == .directory && $0.key == "attachments" }),
              let folders = snapshot.attempt("\(project)/\(parent.name)", { try DiskItem.list(parent.url) })
        else { return [:] }
        return Dictionary(
            folders.filter { $0.type == .directory }.map { ($0.key, $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }
}

private struct DiskItem {
    let name: String
    let url: URL
    let type: URLFileResourceType?

    var key: String { name.lowercased() }

    var isMarkdownFile: Bool {
        key.hasSuffix(".md") && (type == .regular || type == .symbolicLink)
    }

    static func list(_ folder: URL) throws -> [DiskItem] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).compactMap { name in
            guard !name.hasPrefix(".") else { return nil }
            let url = folder.appending(component: name)
            do {
                let type = try url.resourceValues(forKeys: [.fileResourceTypeKey]).fileResourceType
                return DiskItem(name: name, url: url, type: type)
            } catch let error as CocoaError where (error.underlying as? POSIXError)?.code == .ENOENT {
                return nil
            }
        }
    }

    func text() throws -> String {
        if type == .symbolicLink { throw DiskError.linkedFile }
        guard let text = String(validating: try Data(contentsOf: url), as: UTF8.self) else { throw DiskError.notUTF8 }
        return text
    }
}

private enum DiskError: LocalizedError {
    case rootIsNotAFolder(String), rootIsABrokenLink(String), emptyProjectName, linkedFile, notUTF8

    var errorDescription: String? {
        switch self {
        case .rootIsNotAFolder(let path): "This is a file, not a folder: \(path)"
        case .rootIsABrokenLink(let path): "This link leads to a folder that does not exist: \(path)"
        case .emptyProjectName: "The Project needs a name."
        case .linkedFile: "This file is a link. The app does not open links."
        case .notUTF8: "The text of this file is not UTF-8."
        }
    }
}

extension FormatError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .missingHeader: "The first line is not ---."
        case .unclosedHeader: "The header has no --- line at its end."
        case .badLine(let number): "Line \(number) is not correct."
        case .badValue(let key, let value): "The value of \(key) is not correct: \(value)"
        case .missingKey(let key): "The value of \(key) is missing."
        }
    }
}

private extension BoardSnapshot {
    mutating func attempt<Result>(_ path: String, _ action: () throws -> Result) -> Result? {
        do {
            return try action()
        } catch {
            problems.append(FileProblem(path: path, message: error.localizedDescription))
            return nil
        }
    }
}

private func isInFinderOrder(_ first: String, _ second: String) -> Bool {
    let order = first.localizedStandardCompare(second)
    return order == .orderedSame ? first < second : order == .orderedAscending
}
