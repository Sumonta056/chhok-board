@testable import ChhokBoardKit
import AppKit
import Foundation
import ImageIO
import Synchronization
import Testing

private let movedText = "Attachment moved to the Trash"

@MainActor
@Suite(.mainActorLimit, .serialized, .timeLimit(.minutes(2))) struct BoardModelAttachmentTests {
    private let board = TemporaryBoard()
    private let elsewhere = TemporaryBoard()
    private let trash: TestTrash
    private let path = "home/t1.md"
    private let folder = "home/attachments/t1"
    private let key = TaskKey(project: "home", id: "t1")
    private let second = TaskKey(project: "home", id: "t2")

    init() {
        trash = TestTrash(board)
    }

    private func started() async throws -> BoardModel {
        try await makeModel(board, disk: trash.disk)
    }

    private func content() -> [String: Data?] {
        board.items().mapValues(\.content)
    }

    private func source(_ name: String) -> URL {
        elsewhere.root.appending(path: name)
    }

    private func names(_ model: BoardModel, of key: TaskKey? = nil) -> [String] {
        (model.attachments[key ?? self.key] ?? []).map(\.name)
    }

    private func attach(_ names: [String], in model: BoardModel) async throws {
        for name in names {
            let saved = await model.attach(Data(name.utf8), named: name, to: key)
            try #require(saved?.name == name)
        }
        #expect(model.notice == nil)
        #expect(self.names(model) == names)
    }

    private func removeAttachment(_ name: String, in model: BoardModel) async throws -> Notice {
        await model.removeAttachment(name, from: key)
        #expect(!names(model).contains(name))
        let notice = try #require(model.notice)
        #expect(notice.text == movedText)
        _ = try #require(notice.undo)
        return notice
    }

    private func undo(_ notice: Notice, in model: BoardModel) async {
        model.closeNotice(notice)
        await notice.undo?()
    }

    private func expectMessage(_ model: BoardModel, naming names: [String] = []) throws {
        let notice = try #require(model.notice)
        #expect(!notice.text.isEmpty)
        #expect(notice.text != movedText)
        #expect(notice.undo == nil)
        for name in names { #expect(notice.text.contains(name)) }
        #expect(!["ChhokBoardKit", "AttachmentError", "DiskError"].contains { notice.text.contains($0) })
    }

    private func waits(until isDone: () -> Bool) async throws -> Bool {
        let end = ContinuousClock.now + .seconds(20)
        while !isDone(), .now < end { try await Task.sleep(for: .milliseconds(5)) }
        return isDone()
    }

    @Test("T11-08 A source file that is missing or cannot be read gives an error and no half file",
          arguments: [false, true])
    func sourceCannotBeRead(isThere: Bool) async throws {
        let model = try await started()
        if isThere {
            elsewhere.write("plan.pdf", "plan")
            elsewhere.setPermissions(0, of: "plan.pdf")
        }
        let before = content()
        let saved = await model.attach(filesAt: [source("plan.pdf")], to: key)
        #expect(saved == [])
        #expect(content() == before)
        #expect(names(model) == [])
        try expectMessage(model, naming: ["plan.pdf"])
    }

    @Test("T11-08 A source file that disappears during the copy gives an error and no half file")
    func sourceDisappears() async throws {
        let disk = BoardDisk(root: board.root, readFile: { url in
            try FileManager.default.removeItem(at: url)
            return try Data(contentsOf: url)
        })
        let model = try await makeModel(board, disk: disk)
        elsewhere.write("plan.pdf", "plan")
        let before = content()
        let saved = await model.attach(filesAt: [source("plan.pdf")], to: key)
        #expect(saved == [])
        #expect(content() == before)
        #expect(names(model) == [])
        try expectMessage(model, naming: ["plan.pdf"])
    }

    @Test("T11-08 T11-10 When some of many files fail, the others are stored and one message names the failed ones")
    func othersAreStored() async throws {
        let model = try await started()
        elsewhere.write("a.png", "a")
        elsewhere.makeFolder("Photos")
        elsewhere.write("b (1).pdf", "b")
        let urls = ["a.png", "missing.txt", "Photos", "b (1).pdf"].map(source)
        let saved = await model.attach(filesAt: urls, to: key)
        #expect(saved.map(\.name) == ["a.png", "b-1.pdf"])
        #expect(model.attachments[key] == saved)
        #expect(board.names(in: folder) == ["a.png", "b-1.pdf"])
        #expect(board.read("\(folder)/a.png") == "a")
        #expect(board.read("\(folder)/b-1.pdf") == "b")
        #expect(elsewhere.read("a.png") == "a")
        try expectMessage(model, naming: ["missing.txt", "Photos"])
        #expect(model.notice?.text.contains("a.png") == false)
    }

    @Test("T11-10 A folder gives a message, and nothing is copied", arguments: ["Photos", "Notes.rtfd"])
    func folderIsNotCopied(name: String) async throws {
        let model = try await started()
        elsewhere.write("\(name)/x.png", "x")
        let before = content()
        let saved = await model.attach(filesAt: [source(name)], to: key)
        #expect(saved == [])
        #expect(content() == before)
        #expect(names(model) == [])
        try expectMessage(model, naming: [name])
    }

    @Test("T11-12 The model shows an error for a Task whose file an Agent removed")
    func attachToARemovedTask() async throws {
        let model = try await started()
        elsewhere.write("a.png", "a")
        try FileManager.default.removeItem(at: board.root.appending(path: path))
        let before = content()
        #expect(await model.attach(Data([1]), named: "a.png", to: key) == nil)
        try expectMessage(model)
        model.notice = nil
        #expect(await model.attach(filesAt: [source("a.png")], to: key) == [])
        try expectMessage(model)
        #expect(content() == before)
    }

    @Test("T11-13 A file that an Agent adds or removes shows without a restart")
    func agentAddsAFile() async throws {
        let model = try await makeModel(board, disk: trash.disk, changes: FolderWatcher.changes(in:))
        try await Task.sleep(for: .seconds(1))
        model.openTask = key
        board.write("\(folder)/Agent report (1).pdf", "agent")
        #expect(try await waits { names(model) == ["Agent report (1).pdf"] })
        #expect(model.openTask == key)

        try await Task.sleep(for: .seconds(1))
        try FileManager.default.removeItem(at: board.root.appending(path: "\(folder)/Agent report (1).pdf"))
        #expect(try await waits { names(model) == [] })
    }

    @Test("T11-29 A removed Attachment goes to the Trash, and Undo brings it back")
    func removedAttachmentComesBack() async throws {
        let model = try await started()
        try await attach(["a.png"], in: model)
        model.openTask = key
        let before = content()
        let attachments = model.attachments
        let notice = try await removeAttachment("a.png", in: model)
        #expect(names(model) == [])
        #expect(trash.items.map(\.lastPathComponent) == ["a.png"])
        #expect(model.openTask == key)

        await undo(notice, in: model)
        #expect(names(model) == ["a.png"])
        #expect(model.attachments == attachments)
        #expect(content() == before)
        #expect(model.openTask == key)
        #expect(trash.items == [])
        #expect(model.notice == nil)
    }

    @Test("T11-29 The other Attachments and an unsaved title stay during a remove and an Undo")
    func otherWorkStays() async throws {
        let model = try await started()
        try await attach(["a.png", "b.pdf"], in: model)
        model.edit(key) { $0.title = "Edited" }
        let notice = try await removeAttachment("a.png", in: model)
        #expect(names(model) == ["b.pdf"])
        #expect(model.tasks[key]?.title == "Edited")
        await undo(notice, in: model)
        #expect(names(model) == ["a.png", "b.pdf"])
        #expect(model.tasks[key]?.title == "Edited")
        await model.flush()
        #expect(model.saveError == nil)
        #expect(board.read(path).contains("title: Edited\n"))
    }

    @Test("T11-29 Each Undo brings back only its own Attachment, and only one time")
    func eachUndoHasItsOwnFile() async throws {
        let model = try await started()
        try await attach(["a.png", "b.png"], in: model)
        let first = try await removeAttachment("a.png", in: model)
        let last = try await removeAttachment("b.png", in: model)
        await undo(last, in: model)
        #expect(names(model) == ["b.png"])
        await undo(first, in: model)
        #expect(names(model) == ["a.png", "b.png"])
        let before = content()
        await undo(first, in: model)
        #expect(content() == before)
        #expect(names(model) == ["a.png", "b.png"])
        #expect(model.notice == nil)
    }

    @Test("T11-29 The Undo of an Attachment and the Undo of a different Task do not mix")
    func undoOfAnotherTask() async throws {
        let model = try await started()
        try await attach(["a.png"], in: model)
        let file = try await removeAttachment("a.png", in: model)
        await model.trash(second)
        let task = try #require(model.notice)
        #expect(task.text == "Task moved to the Trash")

        await undo(task, in: model)
        #expect(model.tasks[second] != nil)
        #expect(names(model) == [])
        #expect(trash.items.map(\.lastPathComponent) == ["a.png"])
        await undo(file, in: model)
        #expect(names(model) == ["a.png"])
        #expect(trash.items == [])
    }

    @Test("T11-29 An Undo of an Attachment does not stop the Undo of its own Task")
    func undoAfterTheTaskIsRemoved() async throws {
        let model = try await started()
        try await attach(["a.png", "b.png"], in: model)
        let file = try await removeAttachment("a.png", in: model)
        await model.trash(key)
        let task = try #require(model.notice)
        try #require(task.text == "Task moved to the Trash")

        await file.undo?()
        #expect(!content().keys.contains { $0.contains("t1") })
        #expect(model.tasks[key] == nil)
        #expect(model.attachments[key] == nil)

        await undo(task, in: model)
        #expect(model.tasks[key]?.title == "Task t1")
        #expect(names(model) == ["b.png"])
        #expect(board.names(in: folder) == ["b.png"])
        #expect(trash.items.map(\.lastPathComponent) == ["a.png"])
    }

    @Test("T11-22 T11-23 T11-29 A remove that fails shows an error without Undo, and the list is the list on disk",
          arguments: [false, true])
    func removeFails(isMissing: Bool) async throws {
        let model = try await started()
        try await attach(["a.png", "b.png"], in: model)
        if isMissing {
            try FileManager.default.removeItem(at: board.root.appending(path: "\(folder)/a.png"))
        } else {
            trash.refuse(.all)
        }
        let before = content()
        await model.removeAttachment("a.png", from: key)
        try expectMessage(model)
        #expect(names(model) == (isMissing ? ["b.png"] : ["a.png", "b.png"]))
        #expect(content() == before)
        #expect(trash.items == [])
    }

    @Test("T11-24 T11-29 An Undo that fails shows an error and keeps the new file")
    func undoFails() async throws {
        let model = try await started()
        try await attach(["a.png"], in: model)
        let notice = try await removeAttachment("a.png", in: model)
        #expect(await model.attach(Data("new".utf8), named: "a.png", to: key)?.name == "a.png")
        await undo(notice, in: model)
        try expectMessage(model)
        #expect(names(model) == ["a.png"])
        #expect(board.read("\(folder)/a.png") == "new")
        #expect(trash.items.map(\.lastPathComponent) == ["a.png"])
    }

    @Test("T11-30 The main thread stays free while a large file is copied")
    func mainThreadStaysFree() async throws {
        let gate = DispatchSemaphore(value: 0)
        let wasOnMain = Mutex<Bool?>(nil)
        let disk = BoardDisk(root: board.root, readFile: { url in
            wasOnMain.withLock { $0 = Thread.isMainThread }
            guard !Thread.isMainThread else { return try Data(contentsOf: url) }
            if gate.wait(timeout: .now() + 60) == .timedOut { Issue.record("The test did not release the disk in time") }
            return try Data(contentsOf: url)
        })
        let model = try await makeModel(board, disk: disk)
        let data = Data(count: 200_000_000)
        elsewhere.write("film.mov", data)

        let copy = Task { await model.attach(filesAt: [source("film.mov")], to: key) }
        let isBusy = try await waits { wasOnMain.withLock { $0 } != nil }
        model.edit(second) { $0.title = "Typed during the copy" }
        #expect(model.tasks[second]?.title == "Typed during the copy")
        #expect(names(model) == [])
        gate.signal()
        let saved = await copy.value

        #expect(isBusy)
        #expect(wasOnMain.withLock { $0 } == false)
        #expect(saved.map(\.name) == ["film.mov"])
        #expect(model.attachments[key] == saved)
        let isEqual = try Data(contentsOf: try #require(saved.first).url, options: .alwaysMapped) == data
        #expect(isEqual)
        await model.flush()
        #expect(board.read("home/t2.md").contains("Typed during the copy"))
        #expect(model.notice == nil)
    }
}

@MainActor
@Suite(.mainActorLimit) struct PastedContentTests {
    private let board = TemporaryBoard()
    private let elsewhere = TemporaryBoard()
    private let key = TaskKey(project: "home", id: "t1")

    private func image(_ type: NSBitmapImageRep.FileType) throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 6, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        for x in 0..<6 {
            for y in 0..<4 { bitmap.setColor(NSColor(deviceRed: x < 3 ? 1 : 0, green: 0, blue: 1, alpha: 1), atX: x, y: y) }
        }
        return try #require(bitmap.representation(using: type, properties: [:]))
    }

    private func withPasteboard(_ action: (NSPasteboard) throws -> Void) rethrows {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        try action(pasteboard)
    }

    private func expectPNG(_ data: Data) throws {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        #expect(CGImageSourceGetType(source) as String? == "public.png")
        let bitmap = try #require(NSBitmapImageRep(data: data))
        #expect(bitmap.pixelsWide == 6 && bitmap.pixelsHigh == 4)
        let left = try #require(bitmap.colorAt(x: 0, y: 0)), right = try #require(bitmap.colorAt(x: 5, y: 3))
        #expect(left.redComponent > 0.8)
        #expect(right.redComponent < 0.4)
    }

    @Test("T11-11 A pasted image is stored as PNG with the name screenshot.png", arguments: [
        NSBitmapImageRep.FileType.tiff, .png, .jpeg,
    ])
    func pastedImageIsPNG(type: NSBitmapImageRep.FileType) async throws {
        let model = try await makeModel(board)
        let data = try image(type)
        let saved = await model.paste(.image(data), to: key)
        #expect(saved.map(\.name) == ["screenshot.png"])
        #expect(model.attachments[key] == saved)
        let stored = try Data(contentsOf: try #require(saved.first).url)
        try expectPNG(stored)
        if type == .png { #expect(stored == data) }
        #expect(await model.paste(.image(data), to: key).map(\.name) == ["screenshot-2.png"])
        #expect(model.notice == nil)
    }

    @Test("T11-11 Pasted data that is not an image gives an error, and nothing is stored")
    func pastedDataIsBroken() async throws {
        let model = try await makeModel(board)
        let before = board.items().mapValues(\.content)
        #expect(await model.paste(.image(Data("broken".utf8)), to: key) == [])
        let notice = try #require(model.notice)
        #expect(!notice.text.isEmpty)
        #expect(notice.undo == nil)
        #expect(board.items().mapValues(\.content) == before)
    }

    @Test("T11-11 The clipboard gives its TIFF image, and PNG is first when both are there")
    func imageOnTheClipboard() throws {
        let tiff = try image(.tiff), png = try image(.png)
        withPasteboard { pasteboard in
            pasteboard.setData(tiff, forType: .tiff)
            #expect(PastedContent(pasteboard) == .image(tiff))
            pasteboard.setData(png, forType: .png)
            #expect(PastedContent(pasteboard) == .image(png))
        }
    }

    @Test("T11-11 Copied files come before the image of their icon")
    func filesOnTheClipboard() async throws {
        elsewhere.write("plan (1).pdf", "plan")
        let url = elsewhere.root.appending(path: "plan (1).pdf")
        let tiff = try image(.tiff)
        var content: PastedContent?
        withPasteboard { pasteboard in
            pasteboard.writeObjects([url as NSURL])
            pasteboard.addTypes([.tiff], owner: nil)
            pasteboard.setData(tiff, forType: .tiff)
            content = PastedContent(pasteboard)
        }
        guard case .files(let urls) = try #require(content) else {
            Issue.record("The clipboard gave no files")
            return
        }
        #expect(urls.map(\.standardizedFileURL.path) == [url.standardizedFileURL.path])
        let model = try await makeModel(board)
        #expect(await model.paste(.files(urls), to: key).map(\.name) == ["plan-1.pdf"])
        #expect(board.read("home/attachments/t1/plan-1.pdf") == "plan")
    }

    @Test("T11-11 A clipboard with only text or a web link has nothing to attach")
    func textOnTheClipboard() throws {
        withPasteboard { #expect(PastedContent($0) == nil) }
        withPasteboard { pasteboard in
            pasteboard.setString("Text", forType: .string)
            #expect(PastedContent(pasteboard) == nil)
        }
        let link = try #require(NSURL(string: "https://example.com/a.png"))
        withPasteboard { pasteboard in
            pasteboard.writeObjects([link])
            #expect(PastedContent(pasteboard) == nil)
        }
    }
}

@Suite struct AttachmentOpeningTests {
    @Test("T11-06 A file without a type opens in Finder, an image opens large, and another file opens in its app",
          arguments: [
            ("README", AttachmentOpening.finder), ("নোট", .finder), ("Make-file-2", .finder),
            ("a.png", .image), ("PHOTO.JPG", .image), ("scan.tiff", .image), ("ছবি.heic", .image),
            ("plan.pdf", .app), ("note.txt", .app), ("film.mov", .app),
          ])
    func opening(name: String, expected: AttachmentOpening) {
        let url = URL(filePath: "/tmp/attachments/t1").appending(component: name)
        #expect(ChhokBoardKit.Attachment(name: name, url: url).opening == expected)
    }
}
