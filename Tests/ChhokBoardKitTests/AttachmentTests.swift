@testable import ChhokBoardKit
import Foundation
import Testing

@Suite struct AttachmentTests {
    private let board = TemporaryBoard()
    private let trash: TestTrash
    private let key = TaskKey(project: "home", id: "a1")
    private let other = TaskKey(project: "home", id: "b2")
    private let folder = "home/attachments/a1"

    init() {
        trash = TestTrash(board)
        board.write("home/project.md", "---\nname: Home\n---\n")
        board.write("home/a1.md", "---\ntitle: One\nstatus: To Do\n---\n")
        board.write("home/b2.md", "---\ntitle: Two\nstatus: To Do\n---\n")
    }

    private var disk: BoardDisk { trash.disk }

    private func attach(_ names: [String]) async throws -> [ChhokBoardKit.Attachment] {
        var saved: [ChhokBoardKit.Attachment] = []
        for name in names {
            saved.append(try await disk.attach(Data("\(saved.count)".utf8), named: name, to: key))
        }
        return saved
    }

    private func expectStored(_ saved: [ChhokBoardKit.Attachment]) async throws {
        let snapshot = try await disk.load()
        #expect(snapshot.problems == [])
        let loaded = snapshot.attachments[key] ?? []
        #expect(loaded.count == saved.count)
        for (index, attachment) in saved.enumerated() {
            #expect(loaded.contains(attachment))
            #expect(try Data(contentsOf: attachment.url) == Data("\(index)".utf8))
        }
    }

    private func content() -> [String: Data?] {
        board.items().mapValues(\.content)
    }

    private func expectReadable(_ error: (any Error)?) {
        let message = error?.localizedDescription ?? ""
        #expect(!message.isEmpty)
        #expect(!["ChhokBoardKit", "DiskError"].contains { message.contains($0) })
    }

    @Test("T11-04 T11-05 Names are safe and unique")
    func namesAreSafeAndUnique() async throws {
        let board = TemporaryBoard()
        let disk = BoardDisk(root: board.root)
        let project = try await disk.createProject(named: "Home", icon: "home", repository: nil)
        let task = try await disk.createTask(titled: "One", status: "To Do", order: nil, in: project.id)
        let key = TaskKey(project: project.id, id: task.id)
        let names = ["Screen shot (1).png", "Screen shot (1).png", "../../evil.png", ".png", "ছবি.png"]
        var saved: [String] = []
        for name in names { saved.append(try await disk.attach(Data([1]), named: name, to: key).name) }
        #expect(saved == ["Screen-shot-1.png", "Screen-shot-1-2.png", "evil.png", "screenshot.png", "ছবি.png"])
        #expect(try await disk.load().attachments[key]?.count == 5)
    }

    @Test("T11-04 A name stays readable", arguments: [
        ("my [draft] {2}.pdf", "my-draft-2.pdf"),
        ("/Users/me/Desktop/plan.pdf", "plan.pdf"),
        ("keep_this-name.PNG", "keep_this-name.PNG"),
        ("বাংলা নোট (২).txt", "বাংলা-নোট-২.txt"),
        ("Größe & Maß.png", "Größe-Maß.png"),
    ])
    func nameStaysReadable(name: String, expected: String) async throws {
        let saved = try await attach([name])
        #expect(saved.map(\.name) == [expected])
        #expect(board.names(in: "home/attachments") == ["a1"])
        try await expectStored(saved)
    }

    @Test("T11-04 A strange name becomes a safe name", arguments: [
        "", " ", "/", ".", "..", "../..", "....", "???", "???.png", ".pdf", "a:b\\c.png", "a\nb\u{0}.png", "a.p?g",
        ".hidden file.txt", "😀.png",
    ])
    func strangeNameIsSafe(name: String) async throws {
        let before = content()
        let saved = try await attach([name])
        let result = try #require(saved.first)
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-."))
        #expect(!result.name.isEmpty)
        #expect(!result.name.hasPrefix("."))
        #expect(result.name.unicodeScalars.allSatisfy(safe.contains))
        #expect(content().filter { before[$0.key] == nil }.keys.sorted()
            == ["home/attachments", folder, "\(folder)/\(result.name)"])
        try await expectStored(saved)
    }

    @Test("T11-05 Equal names get different names, also with a different letter case", arguments: [
        (["Photo.png", "photo.png", "PHOTO.PNG"], ["Photo.png", "photo-2.png", "PHOTO-3.PNG"]),
        (["a-2.png", "a.png", "a.png"], ["a-2.png", "a.png", "a-3.png"]),
        (["a b.png", "a (b).png"], ["a-b.png", "a-b-2.png"]),
        (["ছবি.png", "ছবি.png"], ["ছবি.png", "ছবি-2.png"]),
        (["\u{E9}.png", "e\u{301}.png"], ["\u{E9}.png", "\u{E9}-2.png"]),
        (["a.png", "a.pdf"], ["a.png", "a.pdf"]),
    ])
    func equalNamesAreDifferent(names: [String], expected: [String]) async throws {
        let saved = try await attach(names)
        #expect(saved.map(\.name) == expected)
        try await expectStored(saved)
    }

    @Test("T11-05 An item of an Agent with an equal name stays the same", arguments: ["file", "folder", "link"])
    func itemOfAgentStays(kind: String) async throws {
        board.write("outside.txt", "outside")
        switch kind {
        case "file": board.write("\(folder)/Photo.png", "agent")
        case "folder": board.write("\(folder)/Photo.png/note.txt", "agent")
        default: board.link("\(folder)/Photo.png", to: "outside.txt")
        }
        let before = content()
        let saved = try await disk.attach(Data("mine".utf8), named: "photo.png", to: key)
        #expect(saved.name == "photo-2.png")
        var expected = before
        expected["\(folder)/photo-2.png"] = Data("mine".utf8)
        #expect(content() == expected)
    }

    @Test("T11-05 Two Tasks can have Attachments with the same name")
    func tasksDoNotShareNames() async throws {
        let first = try await disk.attach(Data("first".utf8), named: "a.png", to: key)
        let second = try await disk.attach(Data("second".utf8), named: "a.png", to: other)
        #expect([first.name, second.name] == ["a.png", "a.png"])
        #expect(board.read("home/attachments/a1/a.png") == "first")
        #expect(board.read("home/attachments/b2/a.png") == "second")
        #expect(try await disk.load().attachments == [key: [first], other: [second]])
    }

    @Test("T11-06 A file without a type is stored without a type")
    func fileWithoutType() async throws {
        let saved = try await attach(["README", "readme", "Make file", "নোট"])
        #expect(saved.map(\.name) == ["README", "readme-2", "Make-file", "নোট"])
        try await expectStored(saved)
    }

    @Test("T11-07 A file with 0 bytes and a file with 200 MB are stored complete", arguments: [0, 200_000_000])
    func sizeIsKept(size: Int) async throws {
        var data = Data(count: size)
        if size > 0 {
            data[size / 2] = 7
            data[size - 1] = 9
        }
        let saved = try await disk.attach(data, named: "file.bin", to: key)
        #expect(saved.name == "file.bin")
        let isEqual = try Data(contentsOf: saved.url, options: .alwaysMapped) == data
        #expect(isEqual)
        #expect(board.names(in: folder) == ["file.bin"])
        #expect(try await disk.load().attachments[key] == [saved])
    }

    @Test("T11-09 A removed Attachment goes to the Trash and a restore brings it back", arguments: [
        ["a.png"], ["a.png", "b.pdf", "ছবি.png"],
    ])
    func trashAndRestore(names: [String]) async throws {
        _ = try await attach(names)
        _ = try await disk.attach(Data("other".utf8), named: "a.png", to: other)
        let before = content()
        let snapshot = try await disk.load()

        let trashed = try await disk.trashAttachment("a.png", of: key)
        #expect(trashed.key == key)
        #expect(trash.items.map(\.lastPathComponent) == ["a.png"])
        #expect(content()["\(folder)/a.png"] == nil)
        let removed = try await disk.load()
        #expect((removed.attachments[key] ?? []).map(\.name) == snapshot.attachments[key]?.map(\.name).filter { $0 != "a.png" })
        #expect(removed.attachments[other] == snapshot.attachments[other])
        #expect(removed.tasks == snapshot.tasks)

        try await disk.restore(trashed)
        #expect(content() == before)
        #expect(try await disk.load() == snapshot)
        #expect(trash.items == [])
    }

    @Test("T11-12 An Attachment for a removed Task gives an error and makes no folder", arguments: [false, true])
    func attachToRemovedTask(hasAttachments: Bool) async throws {
        if hasAttachments { _ = try await attach(["a.png"]) }
        _ = try await disk.trash(key)
        try await expectAttachFails(to: key)
    }

    @Test("T11-12 An Attachment gives an error when an Agent removed only the Task file")
    func attachWithoutTheTaskFile() async throws {
        _ = try await attach(["a.png"])
        try FileManager.default.removeItem(at: board.root.appending(path: "home/a1.md"))
        try await expectAttachFails(to: key)
    }

    @Test("T11-12 An Attachment for a Task of a removed Project gives an error and makes no folder")
    func attachWithoutTheProject() async throws {
        try await expectAttachFails(to: TaskKey(project: "work", id: "a1"))
    }

    @Test("T11-19 A long name is shortened, keeps its type and stays unique", arguments: [
        (String(repeating: "a", count: 300), ".png"),
        (String(repeating: "a", count: 251), ".png"),
        (String(repeating: "\u{E9}", count: 251), ".png"),
        (String(repeating: "ছ", count: 300), ".png"),
        (String(repeating: "ক্ষি", count: 100), ".pdf"),
        (String(repeating: "b", count: 300), ""),
    ])
    func longNameIsShortened(stem: String, type: String) async throws {
        let saved = try await attach([stem + type, stem + type, stem.uppercased() + type])
        #expect(Set(saved.map { $0.name.lowercased() }).count == 3)
        #expect(saved.allSatisfy { $0.name.hasSuffix(type) })
        let first = try #require(saved.first).name.dropLast(type.count)
        #expect(!first.isEmpty)
        #expect(stem.unicodeScalars.starts(with: first.unicodeScalars))
        #expect(board.names(in: folder).count == 3)
        try await expectStored(saved)
    }

    @Test("T11-20 A hidden joiner goes away and does not split the word", arguments: [
        ("র\u{200D}্যাব.png", "র্যাব.png"),
        ("শব্\u{200C}দ নোট.txt", "শব্দ-নোট.txt"),
    ])
    func joinerGoesAway(name: String, expected: String) async throws {
        let saved = try await attach([name])
        #expect(saved.map(\.name) == [expected])
        try await expectStored(saved)
    }

    @Test("T11-21 A name that is empty or a path removes nothing", arguments: [
        "", ".", "..", "/", "../b2/a.png", "../../project.md", "../../a1.md", "../../../outside.txt",
    ])
    func trashOfAPathFails(name: String) async throws {
        board.write("outside.txt", "outside")
        _ = try await attach(["a.png"])
        _ = try await disk.attach(Data("other".utf8), named: "a.png", to: other)
        try await expectTrashFails(name)
    }

    @Test("T11-22 An Attachment that an Agent removed gives an error and changes nothing", arguments: [
        "home/attachments/a1/a.png", "home/attachments/a1", "home/attachments",
    ])
    func trashOfAMissingAttachment(removed: String) async throws {
        _ = try await attach(["a.png", "b.png"])
        try remove(removed)
        try await expectTrashFails("a.png")
    }

    @Test("T11-23 When the Trash does not take the Attachment, an error shows and the file stays")
    func trashRefusesTheAttachment() async throws {
        _ = try await attach(["a.png", "b.png"])
        trash.refuse(.all)
        try await expectTrashFails("a.png")
    }

    @Test("T11-24 A restore does not overwrite a new Attachment with the same name")
    func restoreKeepsTheNewAttachment() async throws {
        _ = try await disk.attach(Data("old".utf8), named: "a.png", to: key)
        let trashed = try await disk.trashAttachment("a.png", of: key)
        let new = try await disk.attach(Data("new".utf8), named: "a.png", to: key)
        try #require(new.name == "a.png")
        let before = content()
        let error = await #expect(throws: (any Error).self) { try await disk.restore(trashed) }
        expectReadable(error)
        #expect(content() == before)
        #expect(board.read("\(folder)/a.png") == "new")
        #expect(try trash.items.map { try Data(contentsOf: $0) } == [Data("old".utf8)])
    }

    @Test("T11-25 The last Attachment comes back when its folders are gone", arguments: [
        "home/attachments/a1", "home/attachments",
    ])
    func restoreWithoutTheFolders(removed: String) async throws {
        _ = try await attach(["a.png"])
        let before = content()
        let snapshot = try await disk.load()
        let trashed = try await disk.trashAttachment("a.png", of: key)
        if before.keys.contains(removed), content().keys.contains(removed) { try remove(removed) }
        try await disk.restore(trashed)
        #expect(content() == before)
        #expect(try await disk.load() == snapshot)
        #expect(trash.items == [])
    }

    @Test("T11-26 A failed write leaves no file and no new folder", arguments: [
        "home", "home/attachments", "home/attachments/a1",
    ])
    func failedWriteLeavesNothing(locked: String) async throws {
        if locked != "home" { _ = try await disk.attach(Data("other".utf8), named: "a.png", to: other) }
        if locked == folder { _ = try await attach(["a.png"]) }
        try refuseNewFiles(in: locked)
        try await expectAttachFails(to: key)
    }

    @Test("T11-27 A link to another folder is not used", arguments: ["home/attachments", "home/attachments/a1"])
    func linkToAnotherFolder(link: String) async throws {
        let outside = TemporaryBoard()
        outside.write("a.png", "outside")
        outside.write("a1/a.png", "outside")
        let parent = board.root.appending(path: link).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            atPath: board.root.appending(path: link).path, withDestinationPath: outside.root.path
        )
        let before = outside.items()
        try await expectAttachFails(to: key)
        try await expectTrashFails("a.png")
        #expect(outside.items() == before)
    }

    @Test("T11-28 A name with two types keeps only the last dot")
    func nameWithTwoTypes() async throws {
        let saved = try await attach(["backup.tar.gz", "backup.tar.gz"])
        #expect(saved.map(\.name) == ["backup-tar.gz", "backup-tar-2.gz"])
        try await expectStored(saved)
    }

    private func remove(_ path: String) throws {
        try FileManager.default.removeItem(at: board.root.appending(path: path))
    }

    private func refuseNewFiles(in path: String) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/chmod")
        process.arguments = [
            "+a", "everyone deny add_file,directory_inherit", board.root.appending(path: path).path,
        ]
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
    }

    private func expectTrashFails(_ name: String) async throws {
        let before = content()
        let error = await #expect(throws: (any Error).self) { try await disk.trashAttachment(name, of: key) }
        expectReadable(error)
        #expect(content() == before)
        #expect(trash.items == [])
    }

    private func expectAttachFails(to key: TaskKey) async throws {
        let before = content()
        let error = await #expect(throws: (any Error).self) {
            try await disk.attach(Data([1]), named: "new.png", to: key)
        }
        expectReadable(error)
        #expect(content() == before)
    }
}
