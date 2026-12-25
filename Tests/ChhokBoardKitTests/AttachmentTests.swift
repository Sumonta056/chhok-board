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

    private func expectAttachFails(to key: TaskKey) async throws {
        let before = content()
        let error = await #expect(throws: (any Error).self) {
            try await disk.attach(Data([1]), named: "new.png", to: key)
        }
        expectReadable(error)
        #expect(content() == before)
    }
}
