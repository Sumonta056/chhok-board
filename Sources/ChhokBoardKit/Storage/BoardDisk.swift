import Foundation

public struct TaskConflict: Equatable, Sendable {
    public let key: TaskKey, mine: BoardTask, theirs: BoardTask, fields: [TaskField]
    public let mineText: String
}

public struct SaveOutcome: Equatable, Sendable {
    public let task: BoardTask
    public let conflict: TaskConflict?
    public var isRemoved = false
}

struct DraftOutcome: Sendable {
    let saved: SaveOutcome
    var hasStatusOfAgent = false
}

public actor BoardDisk {
    public let root: URL

    private let newID: @Sendable (Set<String>) -> String
    let moveToTrash: @Sendable (URL) throws -> URL
    let readFile: @Sendable (URL) throws -> Data
    private var hasLoaded = false

    public init(root: URL) {
        self.init(root: root, newID: BoardTask.newID(avoiding:))
    }

    init(
        root: URL, newID: @escaping @Sendable (Set<String>) -> String = BoardTask.newID(avoiding:),
        moveToTrash: @escaping @Sendable (URL) throws -> URL = BoardDisk.moveToSystemTrash,
        readFile: @escaping @Sendable (URL) throws -> Data = { try Data(contentsOf: $0) }
    ) {
        self.root = root
        self.newID = newID
        self.moveToTrash = moveToTrash
        self.readFile = readFile
    }

    public func load() throws -> BoardSnapshot {
        try prepareRoot()
        var snapshot = BoardSnapshot()
        for folder in try DiskItem.list(root) where folder.type == .directory {
            read(folder, into: &snapshot)
        }
        guard FileManager.default.fileExists(atPath: root.path) else { throw DiskError.missingRoot(root.path) }
        hasLoaded = true
        snapshot.projects.sortInFinderOrder()
        snapshot.problems.sort { $0.path < $1.path }
        return snapshot
    }

    public func createProject(named name: String, icon: String, repository: String?) throws -> BoardProject {
        let name = name.singleLine.cleanName
        guard !name.isEmpty else { throw DiskError.emptyProjectName }
        try prepareRoot()
        let id = try makeProjectFolder(for: name)
        let folder = root.appending(component: id)
        do {
            var project = BoardProject(id: id, name: name)
            project.icon = icon
            project.repository = repository.flatMap { $0.isEmpty ? nil : $0.homeRelativePath }
            let text = try ProjectFile.encode(project, over: nil)
            try Data(text.utf8).write(to: folder.appending(component: "project.md"), options: .atomic)
            return try ProjectFile.decode(text, id: id)
        } catch {
            rmdir(folder.path)
            throw error
        }
    }

    public func createTask(
        titled title: String, status: String, order: Double?, in project: String
    ) throws -> BoardTask {
        let title = title.singleLine
        guard !title.isEmpty else { throw DiskError.emptyTaskTitle }
        guard order?.isFinite != false else { throw DiskError.orderIsNotFinite }
        let folder = try projectFolder(project)
        guard let status = try readProject(project, in: folder).status(named: status)
        else { throw DiskError.unknownStatus(status) }

        var used = try usedTaskIDs(in: folder)
        while true {
            var task = BoardTask(id: newID(used), title: title, status: status.name)
            task.order = order
            let text = try TaskFile.encode(task, over: nil)
            do {
                try writeNewFile(text, to: folder.appending(component: "\(task.id).md"))
                return task
            } catch CocoaError.fileWriteFileExists {
                used.insert(task.id)
            }
        }
    }

    public func save(_ mine: BoardTask, base: BoardTask, in project: String) throws -> SaveOutcome {
        try save(TaskDraft(base: base, mine: mine), in: project).saved
    }

    func save(_ draft: TaskDraft, in project: String) throws -> DraftOutcome {
        let mine = draft.mine
        guard !mine.title.singleLine.isEmpty else { throw DiskError.emptyTaskTitle }
        guard mine.order?.isFinite != false else { throw DiskError.orderIsNotFinite }
        let folder = try projectFolder(project)
        return try rewrite(find: { try taskFile(mine.id, in: folder) }, creating: folder.appending(component: "\(mine.id).md")) { text in
            guard text != nil || !draft.changesOnlyOrder
            else { return (nil, DraftOutcome(saved: SaveOutcome(task: mine, conflict: nil, isRemoved: true))) }
            let statuses = (try? readProject(project, in: folder).statuses.map(\.name)) ?? []
            return try merge(draft, into: text, statuses: statuses, project: project)
        }
    }

    private func merge(
        _ draft: TaskDraft, into text: String?, statuses: [String], project: String
    ) throws -> (text: String?, result: DraftOutcome) {
        let mine = draft.mine
        let defaultStatus = statuses.first ?? draft.base.status
        let mineText = try TaskFile.encode(mine, over: text)
        let mineOnDisk = try TaskFile.decode(mineText, id: mine.id, defaultStatus: defaultStatus)
        guard let text else { return (mineText, DraftOutcome(saved: SaveOutcome(task: mineOnDisk, conflict: nil))) }

        let onDisk = try TaskFile.decode(text, id: mine.id, defaultStatus: defaultStatus)
        let hasStatus = try TaskFile.hasStatus(text)
        var theirs = onDisk
        let isUnchanged = draft.isUnchanged(theirs.status, hasStatus: hasStatus, in: statuses)
        if isUnchanged { theirs.status = mineOnDisk.status }
        let hasStatusOfAgent = !isUnchanged && (!draft.isMoved || theirs.status != mineOnDisk.status)
        let result = TaskMerge.merge(
            mineOnDisk, draft.changes(in: mineOnDisk),
            with: theirs, TaskMerge.changes(from: draft.base, to: theirs).union([.status])
        )
        let conflict = result.conflicts.isEmpty ? nil : TaskConflict(
            key: TaskKey(project: project, id: mine.id), mine: mine, theirs: theirs,
            fields: result.conflicts, mineText: mineText
        )
        func outcome(_ task: BoardTask) -> DraftOutcome {
            DraftOutcome(saved: SaveOutcome(task: task, conflict: conflict), hasStatusOfAgent: hasStatusOfAgent)
        }
        guard result.merged != onDisk || draft.fillsMissingStatus(hasStatus: hasStatus)
        else { return (nil, outcome(onDisk)) }
        let mergedText = try TaskFile.encode(result.merged, over: text)
        return (mergedText, outcome(try TaskFile.decode(mergedText, id: mine.id, defaultStatus: defaultStatus)))
    }

    func taskFile(_ id: String, in folder: URL) throws -> DiskItem? {
        try DiskItem.list(folder) { $0.lowercased().hasSuffix(".md") && $0.dropLast(3) == id }.first
    }

    func projectFolder(_ project: String) throws -> URL {
        guard let folder = try DiskItem.list(root, where: { $0 == project }).first(where: { $0.type == .directory })
        else { throw DiskError.unknownProject(project) }
        return folder.url
    }

    func readProject(_ project: String, in folder: URL) throws -> BoardProject {
        try ProjectFile.decode(projectFile(of: project, in: folder).text(), id: project)
    }

    func projectFile(of project: String, in folder: URL) throws -> DiskItem {
        guard let file = try DiskItem.list(folder, where: { $0.lowercased() == "project.md" }).projectFile
        else { throw DiskError.missingProjectFile(project) }
        return file
    }

    func writeNewFile(_ text: String, to url: URL) throws {
        try Data().write(to: url, options: .withoutOverwriting)
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
        } catch {
            unlink(url.path)
            throw error
        }
    }

    private func usedTaskIDs(in folder: URL) throws -> Set<String> {
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).map { $0.lowercased() }
        let attachments = try DiskItem.list(folder, where: { $0.lowercased() == "attachments" })
            .filter { $0.type == .directory }
            .flatMap { try FileManager.default.contentsOfDirectory(atPath: $0.url.path) }
        return Set(names.filter { $0.hasSuffix(".md") }.map { String($0.dropLast(3)) } + attachments)
    }

    func prepareRoot() throws {
        let files = FileManager.default
        var isFolder: ObjCBool = false
        if files.fileExists(atPath: root.path, isDirectory: &isFolder) {
            guard isFolder.boolValue else { throw DiskError.rootIsNotAFolder(root.path) }
        } else if (try? files.destinationOfSymbolicLink(atPath: root.path)) != nil {
            throw DiskError.rootIsABrokenLink(root.path)
        } else if hasLoaded {
            throw DiskError.missingRoot(root.path)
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
              let file = items.projectFile,
              let project = snapshot.attempt("\(id)/\(file.name)", { try ProjectFile.decode(file.text(), id: id) })
        else { return }
        snapshot.projects.append(project)

        let attachments = attachmentFolders(in: items, of: id, into: &snapshot)
        for item in items where item.isTaskFile {
            let key = TaskKey(project: id, id: String(item.name.dropLast(3)))
            guard let (task, hasStatus) = snapshot.attempt("\(id)/\(item.name)", {
                let text = try item.text()
                let task = try TaskFile.decode(text, id: key.id, defaultStatus: project.statuses[0].name)
                return (task, try TaskFile.hasStatus(text))
            }) else { continue }
            snapshot.tasks[key] = task
            if !hasStatus { snapshot.tasksWithoutStatus.insert(key) }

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

struct DiskItem {
    let name: String
    let url: URL
    let type: URLFileResourceType?

    var key: String { name.lowercased() }

    var isMarkdownFile: Bool {
        key.hasSuffix(".md") && (type == .regular || type == .symbolicLink)
    }

    var isTaskFile: Bool {
        isMarkdownFile && !["project.md", "agents.md", "claude.md"].contains(key)
    }

    static func list(_ folder: URL, where isIncluded: (String) -> Bool = { _ in true }) throws -> [DiskItem] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).compactMap { name in
            guard !name.hasPrefix("."), isIncluded(name) else { return nil }
            return try item(named: name, at: folder.appending(component: name))
        }
    }

    static func item(named name: String, at url: URL) throws -> DiskItem? {
        do {
            let type = try url.resourceValues(forKeys: [.fileResourceTypeKey]).fileResourceType
            return DiskItem(name: name, url: url, type: type)
        } catch let error as CocoaError where (error.underlying as? POSIXError)?.code == .ENOENT {
            return nil
        }
    }

    func text() throws -> String {
        if type == .symbolicLink { throw DiskError.linkedFile }
        guard let text = String(validating: try Data(contentsOf: url), as: UTF8.self) else { throw DiskError.notUTF8 }
        return text
    }
}

private extension [DiskItem] {
    var projectFile: DiskItem? {
        first { $0.isMarkdownFile && $0.key == "project.md" }
    }
}

enum DiskError: LocalizedError {
    case rootIsNotAFolder(String), rootIsABrokenLink(String), missingRoot(String), emptyProjectName, linkedFile, notUTF8
    case readOnlyFile, fileKeepsChanging
    case emptyTaskTitle, orderIsNotFinite, unknownProject(String), missingProjectFile(String), unknownStatus(String)

    var errorDescription: String? {
        switch self {
        case .rootIsNotAFolder(let path): "This is a file, not a folder: \(path)"
        case .rootIsABrokenLink(let path): "This link leads to a folder that does not exist: \(path)"
        case .missingRoot(let path): "This folder does not exist: \(path)"
        case .emptyProjectName: "The Project needs a name."
        case .linkedFile: "This file is a link. The app does not open links."
        case .notUTF8: "The text of this file is not UTF-8."
        case .readOnlyFile: "This file is read-only."
        case .fileKeepsChanging: "A different program changes this file again and again. Try again later."
        case .emptyTaskTitle: "The Task needs a title."
        case .orderIsNotFinite: "The position of the Task is not a correct number."
        case .unknownProject(let project): "The Central Folder has no Project folder “\(project)”."
        case .missingProjectFile(let project): "The folder “\(project)” has no project.md file."
        case .unknownStatus(let status): "The Project has no Status “\(status)”."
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

extension [BoardProject] {
    mutating func sortInFinderOrder() {
        sort { $0.name == $1.name ? isInFinderOrder($0.id, $1.id) : isInFinderOrder($0.name, $1.name) }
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
