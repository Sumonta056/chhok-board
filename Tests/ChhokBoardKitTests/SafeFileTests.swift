@testable import ChhokBoardKit
import Foundation
import Synchronization
import Testing

private let name = "AGENTS.md"
private let new = Data("New text\n".utf8)
private let theirs = Data("Text of a different app\n".utf8)

private final class Disk: Sendable {
    private let calls = Mutex<[UInt32]>([])
    private let code: Int32
    private let beforeCall: @Sendable (UInt32) -> Void

    init(code: Int32, beforeCall: @escaping @Sendable (UInt32) -> Void = { _ in }) {
        self.code = code
        self.beforeCall = beforeCall
    }

    var flags: [UInt32] { calls.withLock { $0 } }

    func rename(_ old: UnsafePointer<CChar>, _ new: UnsafePointer<CChar>, _ flags: UInt32) -> Int32 {
        calls.withLock { $0.append(flags) }
        beforeCall(flags)
        if code == ENOTSUP, flags == 0 { return renamex_np(old, new, 0) }
        errno = code
        return -1
    }
}

@Suite struct SafeFileTests {
    private let folder = TemporaryBoard()

    private var file: URL { folder.root.appending(path: name) }

    @Test("T14-40 Without an exclusive rename, the app makes the new file with the complete text", arguments: [new, Data(), Data(repeating: 65, count: 3_000_000)])
    func makesTheFile(text: Data) throws {
        let disk = Disk(code: ENOTSUP)
        folder.write("normal.md", "")

        #expect(try SafeFile.replace(file, nil, with: text, rename: disk.rename))

        #expect(disk.flags.first == UInt32(RENAME_EXCL))
        #expect(try Data(contentsOf: file) == text)
        #expect(folder.items()[name]?.permissions == folder.items()["normal.md"]?.permissions)
        #expect(folder.names(in: "") == [name, "normal.md"])
    }

    @Test("T14-40 Without an exclusive rename, a file that a different app makes at that moment stays", arguments: [UInt32(RENAME_EXCL), 0])
    func keepsTheFileOfADifferentApp(flags: UInt32) throws {
        let file = file
        let disk = Disk(code: ENOTSUP) { if $0 == flags { try? theirs.write(to: file) } }

        let isDone = try SafeFile.replace(file, nil, with: new, rename: disk.rename)

        let isMade = disk.flags.contains(flags)
        #expect(isDone == !isMade)
        #expect(try Data(contentsOf: file) == (isMade ? theirs : new))
        #expect(folder.names(in: "") == [name])
    }

    @Test("T14-40 Without an exclusive rename, a link that a different app makes at that moment stays")
    func keepsTheLinkOfADifferentApp() throws {
        let folder = folder
        let disk = Disk(code: ENOTSUP) { if $0 != 0 { folder.link(name, to: "gone.md") } }

        #expect(try !SafeFile.replace(file, nil, with: new, rename: disk.rename))

        #expect(folder.items()[name]?.type == .typeSymbolicLink)
        #expect(folder.names(in: "") == [name], "The app writes through the link")
    }

    @Test("T14-40 A different error of the rename still shows, and no file is made", arguments: [EIO, EACCES, ENOSPC, EROFS])
    func showsADifferentError(code: Int32) {
        let disk = Disk(code: code)

        let error = #expect(throws: POSIXError.self) { try SafeFile.replace(file, nil, with: new, rename: disk.rename) }

        #expect(error?.code.rawValue == code)
        #expect(folder.names(in: "") == [])
    }

    @Test("T14-40 An error of the rename keeps the old file", arguments: [EIO, EACCES])
    func keepsTheOldFile(code: Int32) {
        folder.write(name, theirs)
        let before = folder.items()[name]
        let disk = Disk(code: code)

        let error = #expect(throws: POSIXError.self) { try SafeFile.replace(file, theirs, with: new, rename: disk.rename) }

        #expect(error?.code.rawValue == code)
        #expect(disk.flags == [0])
        #expect(folder.items()[name] == before)
    }
}
