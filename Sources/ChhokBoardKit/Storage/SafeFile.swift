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
        let work = try makeWorkFolder(for: file)
        defer { try? FileManager.default.removeItem(at: work) }
        guard isNew || FileManager.default.isWritableFile(atPath: file.path) else { throw DiskError.readOnlyFile }

        let next = work.appending(component: file.lastPathComponent)
        let access = try isNew ? nil : access(to: file)
        if let old {
            guard try copy(file, old, to: next, with: new) else { return false }
        } else {
            try new.write(to: next)
        }
        guard try isCurrent(), try isNew || (self.access(to: file) == access && read(file) == old) else { return false }
        if rename(next.path, file.path, isNew ? UInt32(RENAME_EXCL) : 0) == 0 { return true }
        let code = errno
        if isNew, code == EEXIST { return false }
        if isNew, code == ENOTSUP { return try create(file, with: new) }
        throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }

    static func makeWorkFolder(for file: URL) throws -> URL {
        let files = FileManager.default
        let folder = file.deletingLastPathComponent()
        guard files.fileExists(atPath: folder.path) else { throw SafeFileError.missingFolder(folder.path) }
        guard files.isWritableFile(atPath: folder.path) else { throw SafeFileError.readOnlyFolder(folder.path) }
        return try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: file, create: true)
    }

    static func copy(_ file: URL, _ old: Data, to copy: URL, with new: Data) throws -> Bool {
        do {
            try FileManager.default.copyItem(at: file, to: copy)
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            return false
        }
        guard try read(copy) == old else { return false }
        try new.write(to: copy)
        return true
    }

    static func swap(_ first: URL, _ second: URL) throws -> Bool {
        if renamex_np(first.path, second.path, UInt32(RENAME_SWAP)) == 0 { return true }
        let code = POSIXErrorCode(rawValue: errno) ?? .EIO
        guard code == .ENOENT else { throw POSIXError(code) }
        return false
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
    case notPutBack(String, reason: String)

    var errorDescription: String? {
        switch self {
        case .notAFile: "A folder or a different item has this name. The app needs a text file."
        case .missingFolder(let path): "This folder does not exist: \(path)"
        case .readOnlyFolder(let path): "This folder is read-only: \(path)"
        case .brokenLink(let path): "This link leads to a file that does not exist: \(path)"
        case .keepsChanging: "A different app changes this file at the same time. Close the file there and try again."
        case .notPutBack(let path, let reason):
            "The app could not put back the text of a different program. The text is in \(path). \(reason)"
        }
    }
}
