@testable import ChhokBoardKit
import Foundation
import Testing

private final class OwnTrash {
    private let id: String
    private var urls: [URL] = []

    init(id: String) {
        self.id = id
    }

    deinit {
        for url in urls where Self.exists(url) {
            do {
                try remove(url)
            } catch {
                Issue.record(error, "This test left an item in the Trash: \(url.path)")
            }
        }
    }

    static func exists(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    func track(_ trashed: TrashedTask) -> TrashedTask {
        urls += trashed.moved.map(\.to)
        return trashed
    }

    func remove(_ url: URL) throws {
        let trash = try FileManager.default.url(
            for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false
        )
        try #require(url.deletingLastPathComponent().standardizedFileURL.path == trash.standardizedFileURL.path)
        try #require(url.lastPathComponent.contains(id))
        try FileManager.default.removeItem(at: url)
    }
}

private struct Content: Equatable {
    let type: FileAttributeType?
    let permissions: Int?
    let data: Data?
}

@Suite struct BoardDiskTrashTests {
    private let board = TemporaryBoard()
    private let id: String
    private let trash: OwnTrash

    init() {
        id = "t\(UUID().uuidString.lowercased())"
        trash = OwnTrash(id: id)
        board.write("home/project.md", "---\nname: Home\n---\n")
        board.write("home/b2.md", "---\ntitle: Other\nstatus: Done\n---\nOther text\n")
        board.write("home/attachments/b2/other.txt", "other")
        board.write(file, "---\ntitle: One\nstatus: To Do\norder: 1000\n# A comment of the Agent\nowner: codex\n---\n\nText\n")
    }

    private var disk: BoardDisk { BoardDisk(root: board.root) }
    private var key: TaskKey { TaskKey(project: "home", id: id) }
    private var file: String { "home/\(id).md" }
    private var folder: String { "home/attachments/\(id)" }

    private func attach(in project: String = "home") {
        board.write("\(project)/attachments/\(id)/x.png", Data([0, 1, 255]))
        board.write("\(project)/attachments/\(id)/বাংলা নোট.txt", "note")
    }

    private func moveToTrash(_ key: TaskKey) async throws -> TrashedTask {
        trash.track(try await disk.trash(key))
    }

    private func content() -> [String: Content] {
        board.items().mapValues { Content(type: $0.type, permissions: $0.permissions, data: $0.content) }
    }

    private func isInTrash(_ trashed: TrashedTask) -> Bool {
        !trashed.moved.isEmpty && trashed.moved.allSatisfy { OwnTrash.exists($0.to) }
    }

    private func expectReadable(_ error: (any Error)?) {
        let message = error?.localizedDescription ?? ""
        #expect(!message.isEmpty)
        #expect(!["ChhokBoardKit", "DiskError"].contains { message.contains($0) })
    }

    private func expectRestoreFails(_ trashed: TrashedTask) async {
        let error = await #expect(throws: (any Error).self) { try await disk.restore(trashed) }
        expectReadable(error)
    }

    @Test("T07-01 A Task goes to the Trash with all its files", arguments: [false, true])
    func trashMovesAllFiles(hasAttachments: Bool) async throws {
        if hasAttachments { attach() }
        let before = content()
        let text = board.read(file)
        let trashed = try await moveToTrash(key)
        #expect(trashed.key == key)
        #expect(trashed.moved.count == (hasAttachments ? 2 : 1))
        #expect(isInTrash(trashed))
        #expect(trashed.moved.contains { (try? Data(contentsOf: $0.to)) == Data(text.utf8) })
        #expect(content() == before.filter { !$0.key.contains(id) })
        let snapshot = try await disk.load()
        #expect(snapshot.problems == [])
        #expect(Set(snapshot.tasks.keys) == [TaskKey(project: "home", id: "b2")])
        #expect(Set(snapshot.attachments.keys) == [TaskKey(project: "home", id: "b2")])
    }

    @Test("T07-02 After a restore the board is the same as before", arguments: [false, true])
    func trashAndRestore(hasAttachments: Bool) async throws {
        if hasAttachments { attach() }
        let before = content()
        let snapshot = try await disk.load()
        try #require(snapshot.tasks[key] != nil)
        let trashed = try await moveToTrash(key)
        #expect(content() != before)
        try await disk.restore(trashed)
        #expect(content() == before)
        #expect(try await disk.load() == snapshot)
        #expect(!trashed.moved.contains { OwnTrash.exists($0.to) })
    }

    @Test("T07-02 Two Tasks with the same ID in two Projects go back to their own Projects")
    func restoreAfterTheTrashRenamedAnItem() async throws {
        attach()
        board.write("work/project.md", "---\nname: Work\n---\n")
        board.write("work/\(id).md", "---\ntitle: Work task\nstatus: To Do\n---\n")
        board.write("work/attachments/\(id)/work.txt", "work")
        let before = content()
        let home = try await moveToTrash(key)
        let work = try await moveToTrash(TaskKey(project: "work", id: id))
        #expect(Set((home.moved + work.moved).map(\.to)).count == 4)
        try await disk.restore(home)
        try await disk.restore(work)
        #expect(content() == before)
    }

    @Test("T07-05 A restore does not overwrite a new file with the same ID", arguments: [false, true])
    func restoreKeepsTheNewFile(hasAttachments: Bool) async throws {
        if hasAttachments { attach() }
        let trashed = try await moveToTrash(key)
        board.write(file, "---\ntitle: New\nstatus: Done\n---\n")
        let before = content()
        await expectRestoreFails(trashed)
        #expect(content() == before)
        #expect(isInTrash(trashed))
    }

    @Test("T07-06 A restore fails with a message when the item is no longer in the Trash", arguments: [false, true])
    func restoreFromAnEmptiedTrash(hasAttachments: Bool) async throws {
        if hasAttachments { attach() }
        let trashed = try await moveToTrash(key)
        try #require(isInTrash(trashed))
        for item in trashed.moved { try trash.remove(item.to) }
        let before = content()
        await expectRestoreFails(trashed)
        #expect(content() == before)
    }

    @Test("T07-07 The item stays in the Trash when the Project folder is gone", arguments: [false, true])
    func restoreWithoutTheProjectFolder(hasAttachments: Bool) async throws {
        if hasAttachments { attach() }
        let trashed = try await moveToTrash(key)
        try FileManager.default.removeItem(at: board.root.appending(path: "home"))
        await expectRestoreFails(trashed)
        #expect(board.names(in: "") == [])
        #expect(isInTrash(trashed))
    }

    @Test("T07-08 A trash of a file that an Agent removed does not crash and changes no other Task")
    func trashOfAMissingFile() async throws {
        try FileManager.default.removeItem(at: board.root.appending(path: file))
        let before = content()
        do {
            let trashed = try await moveToTrash(key)
            #expect(trashed.moved.isEmpty)
        } catch {
            expectReadable(error)
        }
        #expect(content() == before)
        #expect(try await disk.load().tasks[key] == nil)
    }

    @Test("T07-10 When the Trash does not take the Task, an error shows and all files stay", arguments: [
        ("home", false), ("home", true), ("home/attachments", true),
    ])
    func trashIsNotAvailable(locked: String, hasAttachments: Bool) async throws {
        if hasAttachments { attach() }
        let snapshot = try await disk.load()
        board.setPermissions(0o555, of: locked)
        defer { board.setPermissions(0o755, of: locked) }
        let before = content()
        let error = await #expect(throws: (any Error).self) { try await moveToTrash(key) }
        expectReadable(error)
        #expect(content() == before)
        #expect(try await disk.load() == snapshot)
    }
}
