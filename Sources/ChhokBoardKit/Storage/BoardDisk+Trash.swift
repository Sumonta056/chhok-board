import Foundation

public struct TrashedTask: Sendable {
    public let key: TaskKey
    let moved: [(from: URL, to: URL)]
}

extension BoardDisk {
    public func trash(_ key: TaskKey) throws -> TrashedTask {
        var moved: [(from: URL, to: URL)] = []
        do {
            for url in try files(of: key) {
                moved.append((from: url, to: try moveToTrash(url)))
            }
        } catch {
            for item in moved.reversed() {
                do {
                    try FileManager.default.moveItem(at: item.to, to: item.from)
                } catch {
                    throw TrashError.staysInTrash(item.from.lastPathComponent)
                }
            }
            throw error
        }
        return TrashedTask(key: key, moved: moved)
    }

    public func restore(_ trashed: TrashedTask) throws {
        let project = try projectFolder(trashed.key.project)
        for item in trashed.moved {
            guard !isMissing(item.to) else { throw TrashError.notInTrash(item.from.lastPathComponent) }
            guard isMissing(item.from) else { throw TrashError.nameIsUsed(item.from.lastPathComponent) }
            for folder in folders(from: project, to: item.from) where !isMissing(folder) && !isFolder(folder) {
                throw AttachmentError.notAFolder(folder.lastPathComponent)
            }
        }

        var newFolders: [URL] = []
        var restored: [(from: URL, to: URL)] = []
        do {
            for item in trashed.moved.reversed() {
                for folder in folders(from: project, to: item.from) where isMissing(folder) {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                    newFolders.append(folder)
                }
                try FileManager.default.moveItem(at: item.to, to: item.from)
                restored.append(item)
            }
        } catch {
            for item in restored { try? FileManager.default.moveItem(at: item.from, to: item.to) }
            for folder in newFolders.reversed() { rmdir(folder.path) }
            throw error
        }
    }

    func isInTrash(_ trashed: TrashedTask) -> Bool {
        trashed.moved.first.map { !isMissing($0.to) } ?? false
    }

    static func moveToSystemTrash(_ url: URL) throws -> URL {
        var result: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &result)
        guard let result else { throw TrashError.unknownPlace(url.lastPathComponent) }
        return result as URL
    }

    private func files(of key: TaskKey) throws -> [URL] {
        let items = try DiskItem.list(projectFolder(key.project))
        guard let file = items.first(where: { $0.isMarkdownFile && $0.name.dropLast(3) == key.id }) else { return [] }
        let parent = items.first { $0.type == .directory && $0.key == "attachments" }
        let folder = try parent.flatMap { parent in
            try DiskItem.list(parent.url) { $0.lowercased() == key.id.lowercased() }.first { $0.type == .directory }
        }
        return [file.url] + (folder.map { [$0.url] } ?? [])
    }

    private func folders(from project: URL, to item: URL) -> [URL] {
        var folder = project
        return item.pathComponents.dropFirst(project.pathComponents.count).dropLast().map { name in
            folder.append(component: name)
            return folder
        }
    }

    private func isFolder(_ url: URL) -> Bool {
        let type = try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
        return type == .typeDirectory
    }

    private func isMissing(_ url: URL) -> Bool {
        do {
            _ = try FileManager.default.attributesOfItem(atPath: url.path)
            return false
        } catch CocoaError.fileReadNoSuchFile {
            return true
        } catch {
            return false
        }
    }
}

private enum TrashError: LocalizedError {
    case unknownPlace(String), staysInTrash(String), notInTrash(String), nameIsUsed(String)

    var errorDescription: String? {
        switch self {
        case .unknownPlace(let name): "macOS did not say where “\(name)” is in the Trash."
        case .staysInTrash(let name): "“\(name)” is in the Trash. The app could not put it back."
        case .notInTrash(let name): "“\(name)” is no longer in the Trash."
        case .nameIsUsed(let name): "“\(name)” exists again. The app does not overwrite it."
        }
    }
}
