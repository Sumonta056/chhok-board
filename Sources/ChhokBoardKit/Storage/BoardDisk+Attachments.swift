import Foundation
import UniformTypeIdentifiers

extension BoardDisk {
    public func attach(_ data: Data, named name: String, to key: TaskKey) throws -> Attachment {
        let project = try projectFolder(of: key)

        var newFolders: [URL] = []
        do {
            let parent = try makeFolder("attachments", in: project, &newFolders)
            let folder = try makeFolder(key.id, in: parent, &newFolders)
            return try store(data, as: AttachmentName(name), in: folder)
        } catch {
            for folder in newFolders.reversed() { rmdir(folder.path) }
            throw error
        }
    }

    public func trashAttachment(_ name: String, of key: TaskKey) throws -> TrashedTask {
        guard let parent = try folder("attachments", in: projectFolder(key.project)),
              let folder = try folder(key.id, in: parent),
              let file = try DiskItem.list(folder, where: { $0 == name }).first(where: { $0.type == .regular })
        else { throw AttachmentError.missingFile(name) }
        return TrashedTask(key: key, moved: [(from: file.url, to: try moveToTrash(file.url))])
    }

    func restoreAttachment(_ trashed: TrashedTask) throws {
        _ = try projectFolder(of: trashed.key)
        try restore(trashed)
    }

    @concurrent
    func readSource(_ url: URL) async throws -> (name: String, data: Data) {
        var file = url
        file.removeAllCachedResourceValues()
        if try file.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile == true {
            file = try URL(resolvingAliasFileAt: file, options: [.withoutUI, .withoutMounting])
        }
        let type = try file.resourceValues(forKeys: [.fileResourceTypeKey]).fileResourceType
        guard type != .directory else { throw AttachmentError.isAFolder }
        guard type == .regular else { throw AttachmentError.isNotAFile }
        return (file.lastPathComponent, try readFile(file))
    }

    private func projectFolder(of key: TaskKey) throws -> URL {
        let project = try projectFolder(key.project)
        let hasTask = try DiskItem.list(project).contains { $0.isTaskFile && $0.name.dropLast(3) == key.id }
        guard hasTask else { throw AttachmentError.missingTask }
        return project
    }

    private func folder(_ name: String, in parent: URL) throws -> URL? {
        let items = try DiskItem.list(parent) { $0.lowercased() == name.lowercased() }
        guard let item = items.first(where: { $0.type == .directory }) ?? items.first else { return nil }
        guard item.type == .directory else { throw AttachmentError.notAFolder(item.name) }
        return item.url
    }

    private func makeFolder(_ name: String, in parent: URL, _ newFolders: inout [URL]) throws -> URL {
        if let folder = try folder(name, in: parent) { return folder }
        let url = parent.appending(component: name)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            newFolders.append(url)
        } catch CocoaError.fileWriteFileExists {}
        guard let folder = try folder(name, in: parent) else { throw AttachmentError.notAFolder(name) }
        return folder
    }

    private func store(_ data: Data, as name: AttachmentName, in folder: URL) throws -> Attachment {
        let partial = folder.appending(component: ".\(UUID().uuidString)")
        defer { unlink(partial.path) }
        do {
            try data.write(to: partial, options: .withoutOverwriting)
        } catch let error as CocoaError {
            let path = folder.appending(component: name.text(avoiding: [])).path
            throw CocoaError(error.code, userInfo: [NSFilePathErrorKey: path])
        }

        var used = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path).map { $0.lowercased() })
        while true {
            let name = name.text(avoiding: used)
            let url = folder.appending(component: name)
            if renamex_np(partial.path, url.path, UInt32(RENAME_EXCL)) == 0 { return Attachment(name: name, url: url) }
            let code = POSIXErrorCode(rawValue: errno) ?? .EIO
            guard code == .EEXIST else { throw POSIXError(code) }
            used.insert(name.lowercased())
        }
    }
}

private struct AttachmentName {
    private static let maximumLength = 255
    private static let maximumTypeLength = 64

    private let stem: String
    private let type: String

    init(_ name: String) {
        let name = name.split(separator: "/").last ?? ""
        let dot = name.lastIndex(of: ".")
        let type = dot.map { Self.safe(name[$0...]) } ?? ""
        let hasType = !type.isEmpty && type.lengthOnDisk <= Self.maximumTypeLength
        let stem = Self.safe(hasType ? name[..<(dot ?? name.endIndex)] : name)
        self.type = hasType ? ".\(type)" : ""
        self.stem = stem.isEmpty ? Self.defaultStem(for: type) : stem
    }

    func text(avoiding used: Set<String>) -> String {
        var name = text(ending: type)
        var number = 2
        while used.contains(name.lowercased()) {
            name = text(ending: "-\(number)\(type)")
            number += 1
        }
        return name
    }

    private func text(ending: String) -> String {
        var short = ""
        var length = ending.lengthOnDisk
        for character in stem {
            length += String(character).lengthOnDisk
            if length > Self.maximumLength { break }
            short.append(character)
        }
        while short.last == "-" { short.removeLast() }
        return (short.isEmpty ? Self.defaultStem(for: type) : short) + ending
    }

    private static func defaultStem(for type: String) -> String {
        let type = UTType(filenameExtension: type.trimmingCharacters(in: ["."]))
        return type?.conforms(to: .image) == true ? "screenshot" : "file"
    }

    private static func safe(_ text: Substring) -> String {
        var words = String.UnicodeScalarView()
        var isBetweenWords = true
        for scalar in text.unicodeScalars where !scalar.properties.isDefaultIgnorableCodePoint {
            if scalar == "-" {
                words.append(scalar)
                isBetweenWords = true
            } else if scalar == "_" || CharacterSet.alphanumerics.contains(scalar),
                      !isBetweenWords || !CharacterSet.nonBaseCharacters.contains(scalar) {
                if isBetweenWords, let last = words.last, last != "-" { words.append("-") }
                words.append(scalar)
                isBetweenWords = false
            } else {
                isBetweenWords = true
            }
        }
        return String(words).trimmingCharacters(in: ["-"])
    }
}

private extension String {
    var lengthOnDisk: Int { max(utf8.count, decomposedStringWithCanonicalMapping.utf8.count) }
}

enum AttachmentError: LocalizedError {
    case missingTask, missingFile(String), notAFolder(String), isAFolder, isNotAFile, brokenImage

    var errorDescription: String? {
        switch self {
        case .missingTask: "The file of this Task does not exist."
        case .missingFile(let name): "The Task has no Attachment “\(name)”."
        case .notAFolder(let name): "“\(name)” is not a folder. The app does not open links."
        case .isAFolder: "This is a folder. Choose the files in the folder."
        case .isNotAFile: "This is not a file."
        case .brokenImage: "The image cannot be read. Copy it again."
        }
    }
}
