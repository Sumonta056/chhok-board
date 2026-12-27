import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import SwiftUI
import Synchronization
import Testing

private nonisolated let empty = TaskKey(project: "home", id: "t3")

private extension Panel {
    var hasEditor: Bool {
        shownElements { $0.contains { Self.text($0, "Role") == "AXTextArea" && Self.text($0, "Label") == "Description" } } ?? false
    }

    var boxes: [String: Bool] {
        shownElements { elements in
            Dictionary(elements.filter { Self.text($0, "Role") == "AXCheckBox" }.map {
                (Self.text($0, "Label") ?? "", ($0.value(forKey: "accessibilityValue") as? NSNumber)?.boolValue ?? false)
            }) { first, _ in first }
        } ?? [:]
    }

    func shownElements<Result>(_ read: ([NSObject]) -> Result) -> Result? {
        app.setAccessibility(true)
        defer { app.setAccessibility(false) }
        return window.contentView.map { read(Self.elements(in: $0)) }
    }

    var titleView: NSTextView? {
        var views = window.contentView.map { [$0] } ?? []
        while let view = views.popLast() {
            if let text = view as? NSTextView, text.accessibilityLabel() == "Title" { return text }
            views += view.subviews
        }
        return nil
    }

    func change(description text: String) async throws {
        try write(text)
        await model.reload()
        await settle()
        try #require(model.tasks[key]?.description == text)
    }

    func expectSaved(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        #expect(model.tasks[key]?.description == text, "The app has a different text", sourceLocation: sourceLocation)
        #expect(try await savedTasks()[key]?.description == text, "The file has a different text", sourceLocation: sourceLocation)
        #expect(model.conflicts.isEmpty, sourceLocation: sourceLocation)
    }
}

private extension BoardDisk {
    func stop(until gate: DispatchSemaphore, isBusy: @Sendable () -> Void) {
        isBusy()
        _ = gate.wait(timeout: .now() + 30)
    }
}

private nonisolated struct NoAnswer: Error {}

private func picture(as type: NSBitmapImageRep.FileType = .png, width: Int = 40, height: Int = 20) throws -> Data {
    let bitmap = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ))
    return try #require(bitmap.representation(using: type, properties: [:]))
}

extension ViewTests {
    @Suite(.serialized, .timeLimit(.minutes(3))) struct PreviewTests {
        @Test("T13-36 A Task with a Description opens in Preview", arguments: [false, true])
        func opensInPreview(showsBoard: Bool) async throws {
            let panel = try await Panel(showsBoard: showsBoard, text: "# Plan\n\nSome **bold** text\n", opensEditor: false)
            defer { panel.close() }
            let texts = panel.shownTextSet()
            #expect(texts.isSuperset(of: ["Write", "Preview", "Plan", "Some bold text"]), "\(texts)")
            #expect(!panel.hasEditor)
        }

        @Test("T13-36 An empty Task opens in Write")
        func opensInWrite() async throws {
            let panel = try await Panel(text: "", opensEditor: false)
            defer { panel.close() }
            #expect(panel.hasEditor)
            #expect(panel.shownTextSet().isSuperset(of: ["Write", "Preview"]))
        }

        @Test("T13-37 The buttons change the mode, and nothing writes the file", arguments: [start, "Text  \n\n\n- [ ] a \n"])
        func buttonsChangeTheMode(_ text: String) async throws {
            let panel = try await Panel(text: text, opensEditor: false)
            defer { panel.close() }
            let before = try panel.file()
            for _ in 0..<2 {
                try panel.pressButton("Write")
                #expect(await panel.waits { panel.hasEditor })
                #expect(panel.text(of: .description) == text)
                try panel.pressButton("Preview")
                #expect(await panel.waits { !panel.hasEditor })
            }
            #expect(!panel.model.hasUnsavedEdits)
            await panel.model.flush()
            #expect(try panel.file() == before, "The app writes the file")
        }

        @Test("T13-38 Preview without a Description shows No description")
        func emptyPreview() async throws {
            let panel = try await Panel(text: "", opensEditor: false)
            defer { panel.close() }
            #expect(!panel.shownTextSet().contains("No description"))
            try panel.pressButton("Preview")
            #expect(await panel.waits { panel.shownTextSet().contains("No description") })
            #expect(!panel.hasEditor)
        }

        @Test("T13-45 A Description with only spaces or empty lines counts as empty", arguments: ["   \n", "\n\n  \n\t\n"])
        func blankDescription(_ text: String) async throws {
            let panel = try await Panel(text: text, opensEditor: false)
            defer { panel.close() }
            let before = try panel.file()
            #expect(panel.hasEditor, "The Task does not open in Write")
            #expect(panel.text(of: .description) == text)
            try panel.pressButton("Preview")
            #expect(await panel.waits { panel.shownTextSet().contains("No description") })
            #expect(!panel.hasEditor)
            await panel.model.flush()
            #expect(try panel.file() == before, "The app writes the file")
        }

        @Test("T13-45 Preview shows No description when an Agent leaves only empty lines")
        func agentLeavesEmptyLines() async throws {
            let panel = try await Panel(text: "Old\n", opensEditor: false)
            defer { panel.close() }
            try await panel.change(description: " \n\n")
            #expect(await panel.waits { panel.shownTextSet().contains("No description") })
            #expect(!panel.hasEditor)
        }

        @Test("T13-39 The mode stays while the person types, deletes the text, and saves")
        func modeStaysDuringTheWork() async throws {
            let panel = try await Panel(text: "", opensEditor: false)
            defer { panel.close() }
            let editor = try await panel.editor()
            editor.type("Text")
            try await panel.expect("Text", in: editor)
            #expect(panel.hasEditor, "The mode changes when the first letter comes")
            editor.selectAll(nil)
            editor.type("")
            try await panel.expect("", in: editor)
            #expect(panel.hasEditor)
            #expect(panel.window.firstResponder === editor, "The editor loses the focus")
        }

        @Test("T13-39 Preview stays and shows the newest text when an Agent changes the file")
        func agentChangesThePage() async throws {
            let panel = try await Panel(text: "Old\n", opensEditor: false)
            defer { panel.close() }
            try await panel.change(description: "New from the *Agent*\n")
            #expect(await panel.waits { panel.shownTextSet().contains("New from the Agent") })
            #expect(!panel.shownTextSet().contains("Old"))
            try await panel.change(description: "")
            #expect(await panel.waits { panel.shownTextSet().contains("No description") })
            #expect(!panel.hasEditor)
        }

        @Test("T13-40 Each Task opens in its own start mode")
        func startModeOfEachTask() async throws {
            let panel = try await Panel(showsBoard: true, opensEditor: false)
            defer { panel.close() }
            try panel.writeOther()
            try panel.write(empty.id, order: 3000)
            await panel.model.reload()
            try panel.pressButton("Write")
            try #require(await panel.waits { panel.hasEditor })
            for (task, hasEditor) in [(other, false), (empty, true), (other, false), (key, false), (empty, true)] {
                panel.model.openTask = task
                await panel.settle()
                #expect(await panel.waits(upTo: .seconds(3)) { panel.hasEditor == hasEditor }, "\(task.id) opens in the wrong mode")
            }
        }

        @Test("T13-41 An unfinished letter is in the text and on the page after the button Preview")
        func letterBeforePreview() async throws {
            let panel = try await Panel()
            defer { panel.close() }
            let editor = try await panel.editor()
            await panel.putCursor(after: "brown", in: editor)
            editor.startLetter("কি")
            await panel.settle()
            try #require(editor.hasMarkedText())
            try panel.pressButton("Preview")
            #expect(await panel.waits { !panel.hasEditor })
            let text = start.replacing("brown", with: "brownকি")
            #expect(await panel.waits { panel.shownTextSet().contains("The quick brownকি fox jumps") })
            try await panel.expectSaved(text)
        }

        @Test("T13-14 A tick in Preview changes only its line of the file")
        func tick() async throws {
            let text = "Text  \n\n- [ ] One\n  - [x] **Two** more\n- [ ] Three\n\nEnd\n"
            let panel = try await Panel(text: text, opensEditor: false)
            defer { panel.close() }
            #expect(panel.boxes == ["One": false, "Two more": true, "Three": false])
            try panel.pressButton("Three")
            await panel.settle()
            try await panel.expectSaved(text.replacing("[ ] Three", with: "[x] Three"))
            #expect(panel.boxes == ["One": false, "Two more": true, "Three": true])
            try panel.pressButton("Two more")
            await panel.settle()
            try await panel.expectSaved(text.replacing("[ ] Three", with: "[x] Three").replacing("[x] **Two", with: "[ ] **Two"))
            #expect(panel.boxes == ["One": false, "Two more": false, "Three": true])
            #expect(!panel.hasEditor)
        }

        @Test("T13-14 A tick in Preview changes nothing when an Agent changed the line in the meantime")
        func tickOfAnOldPage() async throws {
            let panel = try await Panel(text: "- [ ] One\n- [ ] Two\n", opensEditor: false)
            defer { panel.close() }
            defer { panel.app.setAccessibility(false) }
            let press = try panel.preparedPress("One")
            let text = "New line\n\n- [ ] One\n- [ ] Two\n"
            try panel.write(text)
            panel.model.tasks = try await panel.fileTasks()
            let before = try panel.file()
            _ = press()
            #expect(panel.model.tasks[key]?.description == text)
            await panel.settle()
            await panel.model.flush()
            #expect(try panel.file() == before)
        }

        @Test("T13-42 During a conflict of the Description the boxes are off, and the buttons Write and Preview stay on")
        func boxesDuringAConflict() async throws {
            let panel = try await Panel(text: "- [ ] One\n", opensEditor: false)
            defer { panel.close() }
            #expect(panel.isEnabled("One") == [true])
            panel.model.edit(key) { $0.description = "- [ ] One\n- [ ] Mine\n" }
            try panel.write("- [ ] One\n- [ ] Theirs\n")
            await panel.model.flush()
            await panel.settle()
            try #require(panel.model.conflicts[key]?.fields == [.description])
            #expect(panel.isEnabled("One") == [false])
            #expect(!panel.hasEditor)
            for name in ["Write", "Preview"] { #expect(panel.isEnabled(name) == [true], "The button \(name) is off") }
            try panel.pressButton("Write")
            #expect(await panel.waits { panel.hasEditor })
            #expect((try panel.view(of: .description) as? NSTextView)?.isEditable == false, "The text is not locked")
            for name in ["Write", "Preview"] { #expect(panel.isEnabled(name) == [true], "The button \(name) is off") }
            try panel.pressButton("Preview")
            #expect(await panel.waits { !panel.hasEditor })
            await panel.model.resolve(key, choosing: [.description: .theirs])
            await panel.settle()
            #expect(panel.isEnabled("One") == [true])
            #expect(panel.boxes == ["One": false, "Theirs": false])
        }

        @Test("T13-11 Preview says which image is not found, and shows an Attachment of the Task")
        func images() async throws {
            let panel = try await Panel(opensEditor: false)
            defer { panel.close() }
            let file = try #require(await panel.model.attach(try picture(), named: "my shot.png", to: key))
            let sources = ["../secret.png", "/etc/secret.png", "attachments/t2/a.png", "http://example.com/a.png"]
            await panel.model.flush()
            try await panel.change(
                description: "![Shot](\(file.link))\n\n" + sources.map { "![Lost](\($0))\n\n" }.joined() + "End\n"
            )
            let texts = panel.shownTextSet()
            for source in sources { #expect(texts.contains("Image not found: \(source)"), "\(source) has no message") }
            #expect(!texts.contains("Image not found: \(file.link)"))
            #expect(texts.contains("End"))
        }

        @Test("T13-43 A press on an image of the page opens it large")
        func imageOpensLarge() async throws {
            let panel = try await Panel(opensEditor: false)
            defer { panel.close() }
            panel.window.showOutsideTheScreens()
            let file = try #require(await panel.model.attach(try picture(), named: "shot.png", to: key))
            await panel.model.flush()
            try await panel.change(description: "![Login page](\(file.link))\n")
            try #require(await panel.waits { panel.shownTextSet().contains("Login page") }, "The image has no name")
            try panel.pressButton("Login page")
            #expect(await panel.waits { panel.window.sheetCount == 1 })
        }

        @Test("T13-48 An image without an alt text has the name of its file", arguments: ["", " "])
        func imageWithoutAnAltText(_ alt: String) async throws {
            let panel = try await Panel(opensEditor: false)
            defer { panel.close() }
            let file = try #require(await panel.model.attach(try picture(), named: "my shot.png", to: key))
            panel.window.contentView = NSHostingView(
                rootView: MarkdownPreview("![\(alt)](\(file.link))\n\nEnd\n", attachments: [file], onToggle: nil)
                    .environment(panel.model).environment(panel.state)
            )
            await panel.settle()
            #expect(panel.shownTextSet().contains("End"))
            #expect(await panel.waits(upTo: .seconds(3)) { panel.isEnabled(file.name) == [true] }, "The image has no name")
        }

        private nonisolated enum Way: String, CaseIterable, CustomTestStringConvertible {
            case paste, drop

            var testDescription: String { rawValue }
        }

        @Test("T13-49 An image that is stored after the change to Preview still gets its link", arguments: Way.allCases)
        private func imageStoredDuringPreview(_ way: Way) async throws {
            _ = try #require(TestApplication.start())
            let delegate = AppDelegate()
            let panel = try await Panel(delegate: delegate)
            let folder = FileManager.default.temporaryDirectory.appending(path: "ChhokBoardTests-\(UUID().uuidString)")
            let gate = DispatchSemaphore(value: 0)
            defer {
                gate.signal()
                panel.window.identifier = nil
                panel.close()
                try? FileManager.default.removeItem(at: folder)
            }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            panel.model.openTask = key
            panel.window.identifier = NSUserInterfaceItemIdentifier("main")
            let editor = try await panel.editor()
            await panel.putCursor(after: "brown", in: editor)

            let isBusy = Mutex(false)
            Task { await panel.model.disk.stop(until: gate) { isBusy.withLock { $0 = true } } }
            try #require(await panel.waits { isBusy.withLock { $0 } })
            let item = NSPasteboardItem()
            if way == .paste {
                item.setData(try picture(as: .tiff), forType: .tiff)
                let clipboard = try FakeClipboard(item)
                defer { clipboard.end() }
                delegate.paste(editor)
            } else {
                let url = folder.appending(path: "plan.png")
                try picture().write(to: url)
                item.setString(url.absoluteString, forType: .fileURL)
                let drag = try FakeDrag(item, over: editor)
                defer { drag.end() }
                try drag.drop()
            }
            await panel.settle()
            try panel.pressButton("Preview")
            try #require(await panel.waits { !panel.hasEditor })
            try #require(panel.model.attachments[key, default: []].isEmpty, "The image is stored too early")
            gate.signal()

            try #require(await panel.waits { panel.model.attachments[key]?.count == 1 }, "The image is not stored")
            let file = try #require(panel.model.attachments[key]?.first)
            let name = way == .paste ? "screenshot" : "plan"
            let text = start.replacing("brown", with: "brown\n![\(name)](\(file.link))\n")
            _ = await panel.waits(upTo: .seconds(3)) { panel.model.tasks[key]?.description == text }
            try await panel.expectSaved(text)
            #expect(!panel.hasEditor, "The mode changes")
            #expect(await panel.waits(upTo: .seconds(3)) { panel.isEnabled(name) == [true] }, "Preview does not show the image")
        }

        private func pasteHeldImage(showsBoard: Bool = false) async throws -> (panel: Panel, image: HeldImage) {
            _ = try #require(TestApplication.start())
            let delegate = AppDelegate()
            let panel = try await Panel(showsBoard: showsBoard, delegate: delegate)
            let image = try HeldImage()
            do {
                panel.model.openTask = key
                panel.window.identifier = NSUserInterfaceItemIdentifier("main")
                let editor = try await panel.editor()
                await panel.putCursor(after: "brown", in: editor)
                let item = NSPasteboardItem()
                item.setData(try picture(as: .tiff), forType: .tiff)
                let clipboard = try FakeClipboard(item)
                defer { clipboard.end() }
                delegate.paste(editor)
                await panel.settle()
            } catch {
                close(panel, image)
                throw error
            }
            return (panel, image)
        }

        private func close(_ panel: Panel, _ image: HeldImage) {
            image.release()
            panel.window.identifier = nil
            panel.close()
        }

        private func store(_ image: HeldImage, in panel: Panel) async throws -> ChhokBoardKit.Attachment {
            try #require(panel.model.attachments[key, default: []].isEmpty, "The image is stored too early")
            image.release()
            try #require(await panel.waits { panel.model.attachments[key]?.count == 1 }, "The image is not stored")
            return try #require(panel.model.attachments[key]?.first)
        }

        @Test("T13-57 An image that is stored after Preview and back to Write gets its link one time")
        func imageStoredAfterPreviewAndBack() async throws {
            let (panel, image) = try await pasteHeldImage()
            defer { close(panel, image) }
            try panel.pressButton("Preview")
            try #require(await panel.waits { !panel.hasEditor })
            try panel.pressButton("Write")
            try #require(await panel.waits { panel.hasEditor })
            await panel.settle()
            let file = try await store(image, in: panel)
            let text = start.replacing("brown", with: "brown\n![screenshot](\(file.link))\n")
            _ = await panel.waits(upTo: .seconds(3)) { panel.model.tasks[key]?.description == text }
            try await panel.expectSaved(text)
            #expect(panel.text(of: .description) == text, "The view has a different text")
        }

        @Test("T13-58 The link of a late image comes at the moved place and keeps the text of an Agent", arguments: [
            "Agent\n\n" + start, start + "\nAgent\n", start.replacing("First line", with: "- [ ] Agent"),
        ])
        func imageStoredAfterAChangeOfAnAgent(_ new: String) async throws {
            let (panel, image) = try await pasteHeldImage()
            defer { close(panel, image) }
            try panel.pressButton("Preview")
            try #require(await panel.waits { !panel.hasEditor })
            try await panel.change(description: new)
            let file = try await store(image, in: panel)
            let text = new.replacing("brown", with: "brown\n![screenshot](\(file.link))\n")
            _ = await panel.waits(upTo: .seconds(3)) { panel.model.tasks[key]?.description == text }
            try await panel.expectSaved(text)
            #expect(!panel.hasEditor, "The mode changes")
        }

        @Test("T13-59 A late image goes to its own Task, and the other open Task gets no link", arguments: [false, true])
        func imageStoredAfterADifferentTaskOpens(afterPreview: Bool) async throws {
            let (panel, image) = try await pasteHeldImage(showsBoard: true)
            defer { close(panel, image) }
            try panel.writeOther()
            await panel.model.reload()
            if afterPreview {
                try panel.pressButton("Preview")
                try #require(await panel.waits { !panel.hasEditor })
            }
            panel.model.openTask = other
            await panel.settle()
            try #require(await panel.waits { panel.shownTextSet().contains("Other text") })
            try panel.pressButton("Write")
            try #require(await panel.waits { panel.text(of: .description) == "Other text\n" })
            _ = try await panel.editor()
            _ = try await store(image, in: panel)
            await panel.settle()
            let saved = try await panel.savedTasks()
            #expect(panel.text(of: .description) == "Other text\n", "The view has a different text")
            #expect(panel.model.tasks[other]?.description == "Other text\n", "The app has a different text")
            #expect(saved[other]?.description == "Other text\n", "The file has a different text")
            #expect(panel.model.attachments[other, default: []].isEmpty)
            #expect(panel.model.attachments[key]?.count == 1)
        }

        @Test("T13-50 A press on an old page keeps the tick that an Agent made on the same line", arguments: [false, true])
        func tickAfterTheSameTickOfAnAgent(isDone: Bool) async throws {
            let old = "- [\(isDone ? "x" : " ")] One\n- [ ] Two\n", new = "- [\(isDone ? " " : "x")] One\n- [ ] Two\n"
            let panel = try await Panel(text: old, opensEditor: false)
            defer { panel.close() }
            defer { panel.app.setAccessibility(false) }
            let press = try panel.preparedPress("One")
            try panel.write(new)
            panel.model.tasks = try await panel.fileTasks()
            let before = try panel.file()
            _ = press()
            #expect(panel.model.tasks[key]?.description == new)
            await panel.settle()
            await panel.model.flush()
            #expect(try panel.file() == before)
            #expect(panel.boxes == ["One": !isDone, "Two": false])
        }

        @Test("T13-50 A press on a box sends its line, its text and the state that the page showed")
        func pressSendsTheState() async throws {
            let panel = try await Panel(opensEditor: false)
            defer { panel.close() }
            var sent: [String] = []
            panel.window.contentView = NSHostingView(
                rootView: MarkdownPreview("- [ ] One\n- [x] Two\n", attachments: []) { line, text, done in
                    sent.append("\(line) \(text) \(done)")
                }
                .environment(panel.model).environment(panel.state)
            )
            await panel.settle()
            try panel.pressButton("One")
            try panel.pressButton("Two")
            #expect(sent == ["0 One false", "1 Two true"])
        }

        private func showPage(_ text: String, in panel: Panel, loader: WebImageLoader? = nil) async {
            let page = ScrollView { MarkdownPreview(text, attachments: [], onToggle: nil) }
                .environment(panel.model).environment(panel.state)
            panel.window.contentView = if let loader {
                NSHostingView(rootView: page.environment(\.webImageLoader, loader))
            } else {
                NSHostingView(rootView: page)
            }
            await panel.settle()
        }

        @Test("T13-51 An image from a closed port shows that it could not be loaded, with its address")
        func webImageFromAClosedPort() async throws {
            let panel = try await Panel(opensEditor: false)
            defer { panel.close() }
            let address = "https://localhost:1/chart.png"
            await showPage("![Chart](\(address))\n\nEnd\n", in: panel)
            #expect(await panel.waits { panel.shownTextSet().contains("Image could not be loaded: \(address)") })
            #expect(panel.shownTextSet().contains("End"))
        }

        @Test("T13-51 An error or an answer that is no image shows that the image could not be loaded", arguments: [
            nil, Data(), Data("<html>Not found</html>".utf8),
        ])
        func webImageThatCannotLoad(_ answer: Data?) async throws {
            let panel = try await Panel(opensEditor: false)
            defer { panel.close() }
            let address = "https://localhost:1/chart.png"
            let loader = WebImageLoader { _ in
                guard let answer else { throw NoAnswer() }
                return answer
            }
            await showPage("![Chart](\(address))\n\nEnd\n", in: panel, loader: loader)
            #expect(await panel.waits { panel.shownTextSet().contains("Image could not be loaded: \(address)") })
            #expect(!panel.shownTextSet().contains("Loading image: Chart"))
        }

        @Test("T13-61 A server that never finishes, or that answers 404, shows that the image could not be loaded", arguments: [
            WebAnswer.silent, .half, .slow, .missing,
        ])
        func webImageFromABadServer(_ answer: WebAnswer) async throws {
            let panel = try await Panel(opensEditor: false)
            defer { panel.close() }
            let address = "https://localhost:1/chart.png", session = answer.session(try picture())
            defer { session.invalidateAndCancel() }
            let loader = answer == .missing ? WebImageLoader.web(session: session) : .web(session: session, timeout: .milliseconds(300))
            await showPage("![Chart](\(address))\n\nEnd\n", in: panel, loader: loader)
            #expect(await panel.waits { panel.shownTextSet().contains("Image could not be loaded: \(address)") })
            #expect(panel.isEnabled("Chart").isEmpty, "The page shows an image")
        }

        @Test("T13-61 The limit does not stop an image that comes in time")
        func webImageInTime() async throws {
            let panel = try await Panel(opensEditor: false)
            defer { panel.close() }
            let session = WebAnswer.image.session(try picture())
            defer { session.invalidateAndCancel() }
            await showPage("![Chart](https://localhost:1/chart.png)\n", in: panel, loader: .web(session: session))
            #expect(await panel.waits { panel.isEnabled("Chart") == [true] })
        }

        @Test("T13-62 Only the new image shows when the address changes while the old image loads", arguments: [false, true])
        func webImageWithANewAddress(oldComesFirst: Bool) async throws {
            let panel = try await Panel(opensEditor: false)
            defer { panel.close() }
            let old = URL(string: "https://localhost:1/old.png")!, new = URL(string: "https://localhost:1/new.png")!
            let oldData = try picture(), newData = try picture(width: 90, height: 60)
            let answers = HeldAnswers()
            defer { for url in [old, new] { answers.send(Data(), for: url) } }
            func page(_ url: URL) -> some View {
                ScrollView { MarkdownPreview("![Chart](\(url.absoluteString))\n", attachments: [], onToggle: nil) }
                    .environment(panel.model).environment(panel.state)
                    .environment(\.webImageLoader, WebImageLoader { await answers.data(from: $0) })
            }
            func showsNew() -> Bool { panel.frame(ofButton: "Chart")?.size == NSSize(width: 90, height: 60) }

            let host = NSHostingView(rootView: page(old))
            panel.window.contentView = host
            try #require(await panel.waits { answers.isAsked(for: old) }, "The page does not load the old image")
            host.rootView = page(new)
            try #require(await panel.waits { answers.isAsked(for: new) }, "The page does not load the new image")
            if oldComesFirst {
                answers.send(oldData, for: old)
                await panel.settle()
                #expect(panel.isEnabled("Chart").isEmpty, "The page shows the old image")
                #expect(panel.shownTextSet().contains("Loading image: Chart"))
            }
            answers.send(newData, for: new)
            #expect(await panel.waits { showsNew() }, "The page does not show the new image")
            answers.send(oldData, for: old)
            await panel.settle()
            #expect(showsNew(), "The old image takes the place of the new one")
        }

        @Test("T13-52 An image that is loading has a name, and the image takes its place", arguments: ["Chart", "", " "])
        func webImageThatIsLoading(_ alt: String) async throws {
            let panel = try await Panel(opensEditor: false)
            defer { panel.close() }
            let address = "https://localhost:1/chart.png", data = try picture()
            let (answers, answer) = AsyncStream.makeStream(of: Data.self)
            let loader = WebImageLoader { _ in
                for await data in answers { return data }
                throw NoAnswer()
            }
            await showPage("![\(alt)](\(address))\n\nEnd\n", in: panel, loader: loader)
            let name = "Loading image: " + (alt == "Chart" ? alt : address)
            #expect(await panel.waits(upTo: .seconds(3)) { panel.shownTextSet().contains(name) }, "\(panel.shownTextSet())")
            answer.yield(data)
            #expect(await panel.waits { panel.shownTextSet().contains(alt == "Chart" ? alt : "chart.png") })
            #expect(!panel.shownTextSet().contains(name))
        }

        @Test("T13-55 A press on an image from the web opens it large", arguments: ["Chart", ""])
        func webImageOpensLarge(_ alt: String) async throws {
            let panel = try await Panel(opensEditor: false)
            defer { panel.close() }
            panel.window.showOutsideTheScreens()
            let data = try picture(), asked = Mutex<[String]>([])
            let loader = WebImageLoader { url in
                asked.withLock { $0.append(url.absoluteString) }
                return data
            }
            await showPage("![\(alt)](https://localhost:1/chart.png)\n", in: panel, loader: loader)
            let name = alt.isEmpty ? "chart.png" : alt
            try #require(await panel.waits { panel.isEnabled(name) == [true] }, "The image is no button with a name")
            #expect(Set(asked.withLock { $0 }) == ["https://localhost:1/chart.png"])
            try panel.pressButton(name)
            try #require(await panel.waits { panel.window.sheetCount == 1 }, "The image does not open")
            let sheet = try #require(panel.window.openSheet?.contentView)
            panel.app.setAccessibility(true)
            defer { panel.app.setAccessibility(false) }
            let isZoom = await panel.waits(upTo: .seconds(3)) {
                Panel.elements(in: sheet).contains { ["Close the image", "Closes the image"].contains(Panel.text($0, "Help")) }
            }
            #expect(isZoom, "The sheet is not the large image")
            #expect(!Panel.elements(in: sheet).contains { Panel.text($0, "Value") == "This image cannot be read" })
        }

        private func expect(_ text: String, after command: EditCommand, in panel: Panel) async throws {
            #expect(await panel.chooseInEditMenu(command), "\(command.rawValue) is off")
            #expect(panel.text(of: .description) == text, "The view has a different text")
            #expect(panel.model.tasks[key]?.description == text, "The app has a different text")
        }

        @Test("T13-53 Undo and Redo work after Preview and back, and each step gives the exact text")
        func undoAfterPreview() async throws {
            let panel = try await Panel()
            defer { panel.close() }
            let editor = try await panel.editor()
            await panel.putCursor(after: "brown", in: editor)
            editor.type(" red")
            await panel.settle()
            await panel.select("Last", in: editor)
            editor.type("Final")
            await panel.settle()
            let first = start.replacing("brown", with: "brown red"), second = first.replacing("Last", with: "Final")
            try #require(panel.model.tasks[key]?.description == second)
            for _ in 0..<2 {
                try panel.pressButton("Preview")
                try #require(await panel.waits { !panel.hasEditor })
                try panel.pressButton("Write")
                try #require(await panel.waits { panel.hasEditor })
                _ = try await panel.editor()
                await panel.settle()
                #expect(panel.text(of: .description) == second)
                try await expect(first, after: .undo, in: panel)
                try await expect(start, after: .undo, in: panel)
                try await expect(first, after: .redo, in: panel)
                try await expect(second, after: .redo, in: panel)
            }
            try await panel.expectSaved(second)
        }

        @Test("T13-54 Undo and Redo while Preview is open do not change the Description")
        func undoDuringPreview() async throws {
            let panel = try await Panel()
            defer { panel.close() }
            let editor = try await panel.editor()
            await panel.putCursor(after: "brown", in: editor)
            editor.type(" red")
            await panel.settle()
            let text = start.replacing("brown", with: "brown red")
            try panel.pressButton("Preview")
            try #require(await panel.waits { !panel.hasEditor })
            await panel.settle()
            for command in [EditCommand.undo, .redo, .undo] { _ = await panel.chooseInEditMenu(command) }
            panel.undoAll()
            await panel.settle()
            #expect(panel.shownTextSet().contains("The quick brown red fox jumps"))
            #expect(!panel.hasEditor)
            try await panel.expectSaved(text)
        }

        private nonisolated enum Change: String, CaseIterable, CustomTestStringConvertible {
            case tick, agent

            var testDescription: String { rawValue }
        }

        @Test(
            "T13-60 Undo and Redo in Write keep a tick and the text of an Agent that came during Preview",
            arguments: Change.allCases, [EditCommand.undo, .redo]
        )
        private func undoAfterAChangeDuringPreview(_ change: Change, _ command: EditCommand) async throws {
            let old = "- [ ] One\n\n" + start
            let panel = try await Panel(text: old)
            defer { panel.close() }
            let editor = try await panel.editor()
            await panel.putCursor(after: "brown", in: editor)
            editor.type(" red")
            await panel.settle()
            if command == .redo { try #require(await panel.chooseInEditMenu(.undo)) }
            await panel.model.flush()
            let typed = old.replacing("brown", with: "brown red"), before = command == .undo ? typed : old
            try #require(panel.model.tasks[key]?.description == before)

            try panel.pressButton("Preview")
            try #require(await panel.waits { !panel.hasEditor })
            if change == .tick {
                try panel.pressButton("One")
            } else {
                try await panel.change(description: "Agent\n\n" + before)
            }
            await panel.settle()
            func changed(_ text: String) -> String {
                change == .tick ? text.replacing("[ ] One", with: "[x] One") : "Agent\n\n" + text
            }
            try #require(panel.model.tasks[key]?.description == changed(before))

            try panel.pressButton("Write")
            try #require(await panel.waits { panel.hasEditor })
            _ = try await panel.editor()
            await panel.settle()
            for _ in 0..<5 { _ = await panel.chooseInEditMenu(command) }
            let text = try #require(panel.text(of: .description))
            #expect([changed(old), changed(typed)].contains(text), "\(command.rawValue) damages the text")
            try await panel.expectSaved(text)
        }

        private func pressModeKeys(in window: NSWindow) throws -> Bool {
            window.performKeyEquivalent(with: try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: "p", charactersIgnoringModifiers: "P",
                isARepeat: false, keyCode: 35
            )))
        }

        @Test("T13-56 Command-Shift-P with the focus in the title changes the mode and keeps the title")
        func modeKeysInTheTitle() async throws {
            let panel = try await Panel(opensEditor: false)
            defer { panel.close() }
            for hasEditor in [true, false] {
                let title = try #require(panel.titleView)
                try panel.moveFocus(to: title)
                await panel.settle()
                title.setSelectedRange(NSRange(location: title.string.utf16.count, length: 0))
                title.type("!")
                await panel.settle()
                let text = hasEditor ? "Alpha beta!" : "Alpha beta!!"
                try #require(panel.model.tasks[key]?.title == text)
                #expect(try pressModeKeys(in: panel.window), "The keys do nothing")
                #expect(await panel.waits(upTo: .seconds(3)) { panel.hasEditor == hasEditor }, "The mode does not change")
                await panel.settle()
                #expect(panel.titleView?.string == text)
                #expect(try await panel.savedTasks()[key]?.title == text)
                #expect(panel.model.tasks[key]?.description == start)
            }
        }

        @Test("T13-56 Command-Shift-P to the sheet or to the window below it keeps the mode", arguments: ["sheet", "window"])
        func modeKeysDuringASheet(_ target: String) async throws {
            let panel = try await Panel(opensEditor: false)
            defer {
                panel.window.identifier = nil
                panel.close()
            }
            panel.window.identifier = NSUserInterfaceItemIdentifier("main")
            panel.window.showOutsideTheScreens()
            let file = try #require(await panel.model.attach(try picture(), named: "shot.png", to: key))
            await panel.model.flush()
            try await panel.change(description: "![Login page](\(file.link))\n")
            try #require(await panel.waits { panel.isEnabled("Login page") == [true] })
            try panel.pressButton("Login page")
            try #require(await panel.waits { panel.window.attachedSheet != nil })
            let sheet = try #require(panel.window.attachedSheet)
            await panel.settle()
            _ = try pressModeKeys(in: target == "sheet" ? sheet : panel.window)
            await panel.settle()
            #expect(!panel.hasEditor, "The mode changes behind the sheet")
        }

        private func showConflict(in panel: Panel, _ mine: String, _ theirs: String) async throws {
            panel.model.edit(key) { $0.description = mine }
            try panel.write(theirs)
            await panel.model.flush()
            try #require(panel.model.conflicts[key]?.fields == [.description])
            panel.state.comparedTask = key
            panel.window.setContentSize(NSSize(width: 900, height: 900))
            panel.window.contentView = NSHostingView(
                rootView: ConflictSheet(key: key).environment(panel.model).environment(panel.state)
            )
            await panel.settle()
        }

        @Test("T13-47 Two versions that look the same as pages show their exact text", arguments: [
            ("Read the [docs](https://a.b/one)", "Read the [docs](https://a.b/two)"),
            ("# Plan\n\n- [ ] See [docs](https://a.b)", "# Plan\n\n- [ ] See [docs](https://c.d)"),
            ("Some *thin* and **bold** text", "Some _thin_ and __bold__ text"),
            ("- One\n- Two", "* One\n* Two"),
        ])
        func versionsWithTheSamePage(_ mine: String, _ theirs: String) async throws {
            let panel = try await Panel(opensEditor: false)
            defer { panel.close() }
            try await showConflict(in: panel, mine + "\n", theirs + "\n")
            let texts = panel.shownTextSet()
            #expect(texts.isSuperset(of: [mine, theirs]), "\(texts)")
            #expect(!texts.contains("The versions differ only in spaces or line breaks."))
        }

        @Test("T13-47 Two versions that differ only in the language of a code block show their exact text")
        func versionsWithADifferentCodeLanguage() async throws {
            let mine = "Text\n\n```swift\nlet a = 1\n```"
            let theirs = "Text\n\n```python\nlet a = 1\n```"
            let panel = try await Panel(opensEditor: false)
            defer { panel.close() }
            try await showConflict(in: panel, mine + "\n", theirs + "\n")
            let texts = panel.shownTextSet()
            #expect(texts.isSuperset(of: [mine, theirs]), "\(texts)")
        }

        @Test("T13-47 Two versions that differ only in the address of a web image show their exact text")
        func versionsWithADifferentWebImage() async throws {
            let mine = "Text\n\n![Chart](https://localhost:1/one.png)"
            let theirs = "Text\n\n![Chart](https://localhost:1/two.png)"
            let panel = try await Panel(opensEditor: false)
            defer { panel.close() }
            try await showConflict(in: panel, mine + "\n", theirs + "\n")
            let texts = panel.shownTextSet()
            #expect(texts.isSuperset(of: [mine, theirs]), "\(texts)")
        }

        @Test("T13-47 Two versions that look different stay pages")
        func versionsWithDifferentPages() async throws {
            let panel = try await Panel(opensEditor: false)
            defer { panel.close() }
            try await showConflict(
                in: panel, "Read the [docs](https://a.b)\n\n- [ ] One\n", "Read the [docs](https://c.d)\n\n- [x] One\n"
            )
            #expect(panel.shownTextSet().contains("Read the docs"))
            #expect(!panel.shownTexts().contains("https://"))
            #expect(panel.checkBoxNames == ["One", "One"])
        }

        @Test("T13-44 The question about a conflict shows both versions as pages, and their boxes are off")
        func conflictSheet() async throws {
            let panel = try await Panel(opensEditor: false)
            defer { panel.close() }
            try await showConflict(in: panel, "My **bold** text\n\n- [ ] Mine\n", "# Their title\n\n- [x] Theirs\n")
            #expect(panel.shownTextSet().isSuperset(of: ["My bold text", "Their title"]))
            #expect(panel.boxes == ["Mine": false, "Theirs": true])
            for name in ["Mine", "Theirs"] { #expect(panel.isEnabled(name) == [false]) }
        }
    }
}
