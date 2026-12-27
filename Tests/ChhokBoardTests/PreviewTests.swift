import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import SwiftUI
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

private func picture() throws -> Data {
    let bitmap = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 20, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ))
    return try #require(bitmap.representation(using: .png, properties: [:]))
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
