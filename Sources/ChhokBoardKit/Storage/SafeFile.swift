import Foundation

enum SafeFile {
    static func read(_ file: URL) throws -> Data? {
        let type: FileAttributeType?
        do {
            type = try FileManager.default.attributesOfItem(atPath: file.path)[.type] as? FileAttributeType
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
        switch type {
        case .typeRegular: return try Data(contentsOf: file)
        case .typeSymbolicLink: throw DiskError.linkedFile
        default: throw SafeFileError.notAFile
        }
    }

    @discardableResult
    static func replace(
        _ file: URL, _ old: Data?, with new: Data, isCurrent: () throws -> Bool = { true }
    ) throws -> Bool {
        let isNew = old == nil
        let files = FileManager.default
        let folder = file.deletingLastPathComponent()
        guard files.fileExists(atPath: folder.path) else { throw SafeFileError.missingFolder(folder.path) }
        guard files.isWritableFile(atPath: folder.path) else { throw SafeFileError.readOnlyFolder(folder.path) }
        guard isNew || files.isWritableFile(atPath: file.path) else { throw DiskError.readOnlyFile }

        let work = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: file, create: true)
        defer { try? files.removeItem(at: work) }
        let next = work.appending(component: file.lastPathComponent)
        if !isNew {
            try files.copyItem(at: file, to: next)
            guard try read(next) == old else { return false }
        }
        try new.write(to: next)
        guard try isCurrent() else { return false }
        if renamex_np(next.path, file.path, isNew ? UInt32(RENAME_EXCL) : 0) == 0 { return true }
        let code = errno
        if isNew, code == EEXIST { return false }
        throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }
}

enum SafeFileError: LocalizedError {
    case notAFile, missingFolder(String), readOnlyFolder(String), brokenLink(String), keepsChanging

    var errorDescription: String? {
        switch self {
        case .notAFile: "A folder or a different item has this name. The app needs a text file."
        case .missingFolder(let path): "This folder does not exist: \(path)"
        case .readOnlyFolder(let path): "This folder is read-only: \(path)"
        case .brokenLink(let path): "This link leads to a file that does not exist: \(path)"
        case .keepsChanging: "A different app changes this file at the same time. Close the file there and try again."
        }
    }
}
