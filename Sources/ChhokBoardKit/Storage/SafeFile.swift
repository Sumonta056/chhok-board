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
        _ file: URL, _ old: Data?, with new: Data, isCurrent: () throws -> Bool = { true },
        rename: (UnsafePointer<CChar>, UnsafePointer<CChar>, UInt32) -> Int32 = renamex_np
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
        let access = try isNew ? nil : access(to: file)
        if !isNew {
            try files.copyItem(at: file, to: next)
            guard try read(next) == old else { return false }
        }
        try new.write(to: next)
        guard try isCurrent(), try isNew || self.access(to: file) == access, try read(file) == old else { return false }
        if rename(next.path, file.path, isNew ? UInt32(RENAME_EXCL) : 0) == 0 { return true }
        let code = errno
        if isNew, code == EEXIST { return false }
        if isNew, code == ENOTSUP { return try create(file, with: new) }
        throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }

    private static func create(_ file: URL, with data: Data) throws -> Bool {
        let descriptor = open(file.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o666)
        guard descriptor >= 0 else {
            if errno == EEXIST { return false }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: data)
            try handle.synchronize()
            return isSame(descriptor, file)
        } catch {
            if isSame(descriptor, file) { unlink(file.path) }
            throw error
        }
    }

    private static func isSame(_ descriptor: Int32, _ file: URL) -> Bool {
        var open = stat()
        var named = stat()
        return fstat(descriptor, &open) == 0 && lstat(file.path, &named) == 0
            && open.st_dev == named.st_dev && open.st_ino == named.st_ino
    }

    private static func access(to file: URL) throws -> NSFileSecurity? {
        try URL(filePath: file.path).resourceValues(forKeys: [.fileSecurityKey]).fileSecurity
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
