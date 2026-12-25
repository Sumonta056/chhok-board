import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import SwiftUI
import Testing

private nonisolated let own = "# My rules\n\nKeep this.\n"

private nonisolated struct OldButton: CustomTestStringConvertible {
    let name: String
    let state: NoteState
    let newState: NoteState

    var testDescription: String { "\(name), and the new state is \(newState)" }

    static let all = [
        OldButton(name: "Add note", state: .missing, newState: .different),
        OldButton(name: "Update note", state: .different, newState: .missing),
        OldButton(name: "Remove note", state: .current, newState: .different),
        OldButton(name: "Remove note", state: .different, newState: .current),
    ]
}

extension ViewTests {
    @Suite(.serialized, .timeLimit(.minutes(2))) struct AgentSettingsTests {
        private func makeHome(_ text: String? = own) throws -> URL {
            let home = FileManager.default.temporaryDirectory.appending(path: "ChhokBoardTests-home-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            if let text { for file in NoteInstaller(home: home).globalFiles { try write(text, to: file) } }
            return home
        }

        private func write(_ text: String, to file: URL) throws {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }

        private func content(of files: [URL]) throws -> [TaskOnDisk] {
            try files.map { file in
                TaskOnDisk(
                    content: try Data(contentsOf: file),
                    changed: try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
                )
            }
        }

        private func show(_ view: some View, in panel: Panel) async {
            panel.window.contentView = NSHostingView(rootView: view.environment(panel.model).environment(panel.state))
            panel.window.contentView?.layoutSubtreeIfNeeded()
            panel.app.setAccessibility(true)
            await panel.settle()
        }

        private func close(_ panel: Panel) {
            panel.app.setAccessibility(false)
            panel.close()
        }

        private func buttons(_ name: String, in panel: Panel) -> [NSObject] {
            guard let content = panel.window.contentView else { return [] }
            return Panel.elements(in: content).filter { element in
                Panel.text(element, "Role") == "AXButton"
                    && ["Label", "Title"].contains { Panel.text(element, $0)?.hasPrefix(name) == true }
            }
        }

        private func shows(_ text: String, in panel: Panel) -> Bool {
            guard let content = panel.window.contentView else { return false }
            return Panel.elements(in: content).contains { element in
                ["Label", "Value", "Title"].contains { Panel.text(element, $0)?.contains(text) == true }
            }
        }

        @Test("T14-29 The Agents tab changes a file only after the click, and it shows the state")
        func changesAFileOnlyAfterTheClick() async throws {
            let home = try makeHome()
            defer { try? FileManager.default.removeItem(at: home) }
            let files = NoteInstaller(home: home).globalFiles
            let before = try content(of: files)
            let panel = try await Panel()
            defer { close(panel) }

            await show(AgentSettings(home: home, isLocked: false), in: panel)
            try #require(await panel.waits { buttons("Add note", in: panel).count == 2 })
            #expect(buttons("Remove note", in: panel).isEmpty)
            #expect(shows(AgentGuide.globalNote(root: AppPaths.root.path), in: panel), "The exact text of the note does not show")
            #expect(try content(of: files) == before, "The app changes a file before the click")

            #expect(Panel.ask(buttons("Add note", in: panel)[0], "accessibilityPerformPress"))
            #expect(await panel.waits { buttons("Remove note", in: panel).count == 1 })
            let note = AgentGuide.globalNote(root: AppPaths.root.path)
            #expect(try String(decoding: content(of: files)[0].content, as: UTF8.self) == NoteBlock.adding(note, to: own))
            #expect(try content(of: files)[1] == before[1], "The click changes the other file")

            let remove = try #require(buttons("Remove note", in: panel).first)
            #expect(Panel.ask(remove, "accessibilityPerformPress"))
            #expect(await panel.waits { buttons("Add note", in: panel).count == 2 })
            #expect(try content(of: files).map(\.content) == before.map(\.content))
        }

        @Test("T14-11 The Agents tab shows the error for a file without write permission")
        func showsTheError() async throws {
            let home = try makeHome()
            defer { try? FileManager.default.removeItem(at: home) }
            let installer = NoteInstaller(home: home)
            let file = installer.globalFiles[0]
            try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
            let error = try #require(#expect(throws: (any Error).self) { try installer.install("My note", in: file) })
            let panel = try await Panel()
            defer { close(panel) }

            await show(AgentSettings(home: home, isLocked: false), in: panel)
            try #require(await panel.waits { buttons("Add note", in: panel).count == 2 })
            #expect(!shows(error.localizedDescription, in: panel))
            #expect(Panel.ask(buttons("Add note", in: panel)[0], "accessibilityPerformPress"))

            #expect(await panel.waits { shows(error.localizedDescription, in: panel) }, "The window does not show the error")
            #expect(buttons("Add note", in: panel).count == 2)
            #expect(try String(decoding: content(of: [file])[0].content, as: UTF8.self) == own)
        }

        @Test("T14-30 The note buttons of the Agents tab are off in a test")
        func buttonsAreOffInATest() async throws {
            let home = try makeHome()
            defer { try? FileManager.default.removeItem(at: home) }
            let panel = try await Panel()
            defer { close(panel) }
            try #require(AppPaths.isTest)

            await show(AgentSettings(home: home), in: panel)
            try #require(await panel.waits { buttons("Add note", in: panel).count == 2 })
            #expect(buttons("Add note", in: panel).allSatisfy { !Panel.ask($0, "isAccessibilityEnabled") })
        }

        @Test("T14-30 The Project settings show the repository note, tell that the team sees it, and have no active button in a test")
        func projectSettings() async throws {
            let repository = try makeHome(nil)
            defer { try? FileManager.default.removeItem(at: repository) }
            let file = repository.appending(path: "CLAUDE.md")
            try write(own, to: file)
            let before = try content(of: [file])
            let panel = try await Panel()
            defer { close(panel) }

            await show(ProjectSettingsSheet(id: key.project), in: panel)
            #expect(buttons("Add note", in: panel).isEmpty, "A project without a repository has a note button")

            try panel.write(file: "---\nname: Home\nrepository: \(repository.path)\n---\n", to: "project.md")
            await panel.model.reload()
            #expect(await panel.waits { buttons("Add note", in: panel).count == 1 })
            #expect(buttons("Add note", in: panel).allSatisfy { !Panel.ask($0, "isAccessibilityEnabled") })
            #expect(shows("Your team can see this change in git", in: panel))
            #expect(try content(of: [file]) == before)
            #expect(try FileManager.default.contentsOfDirectory(atPath: repository.path) == ["CLAUDE.md"])
        }

        private func showSettings(_ repository: URL, in panel: Panel) async throws {
            try panel.write(file: "---\nname: Home\nrepository: \(repository.path)\n---\n", to: "project.md")
            await panel.model.reload()
            await show(ProjectSettingsSheet(id: key.project, isLocked: false), in: panel)
            try #require(await panel.waits { buttons("Add note", in: panel).count == 1 })
        }

        @Test("T14-29 The Project settings change the file of the repository only after the click")
        func projectSettingsAfterTheClick() async throws {
            let repository = try makeHome(nil)
            defer { try? FileManager.default.removeItem(at: repository) }
            let file = repository.appending(path: "CLAUDE.md")
            try write(own, to: file)
            let before = try content(of: [file])
            let panel = try await Panel()
            defer { close(panel) }

            try await showSettings(repository, in: panel)
            #expect(await panel.waits { buttons("Add note", in: panel).allSatisfy { Panel.ask($0, "isAccessibilityEnabled") } })
            #expect(try content(of: [file]) == before, "The app changes a file before the click")
            #expect(Panel.ask(try #require(buttons("Add note", in: panel).first), "accessibilityPerformPress"))
            #expect(await panel.waits { buttons("Remove note", in: panel).count == 1 })

            let project = try #require(panel.model.projects.first)
            let note = AgentGuide.repositoryNote(root: AppPaths.root.path, project: project)
            #expect(try String(decoding: content(of: [file])[0].content, as: UTF8.self) == NoteBlock.adding(note, to: own))
            #expect(try FileManager.default.contentsOfDirectory(atPath: repository.path) == ["CLAUDE.md"])
        }

        @Test("T14-33 The button is off when the folder of the repository does not exist")
        func missingRepository() async throws {
            let repository = FileManager.default.temporaryDirectory.appending(path: "ChhokBoardTests-gone-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: repository) }
            let panel = try await Panel()
            defer { close(panel) }

            try await showSettings(repository, in: panel)
            #expect(await panel.waits { buttons("Add note", in: panel).allSatisfy { !Panel.ask($0, "isAccessibilityEnabled") } })
            _ = buttons("Add note", in: panel).map { Panel.ask($0, "accessibilityPerformPress") }
            await panel.settle()
            #expect(!FileManager.default.fileExists(atPath: repository.path), "The app makes the folder")
        }

        @Test("T14-33 A click does not make the folder of a repository that goes away while the settings show")
        func repositoryGoesAway() async throws {
            let repository = try makeHome(nil)
            defer { try? FileManager.default.removeItem(at: repository) }
            let panel = try await Panel()
            defer { close(panel) }

            try await showSettings(repository, in: panel)
            try #require(await panel.waits { buttons("Add note", in: panel).allSatisfy { Panel.ask($0, "isAccessibilityEnabled") } })
            try FileManager.default.removeItem(at: repository)
            _ = buttons("Add note", in: panel).map { Panel.ask($0, "accessibilityPerformPress") }
            await panel.settle()
            #expect(!FileManager.default.fileExists(atPath: repository.path), "The app makes the folder")
        }

        private func isEnabled(_ buttons: [NSObject]) -> Bool {
            !buttons.isEmpty && buttons.allSatisfy { Panel.ask($0, "isAccessibilityEnabled") }
        }

        @Test("T14-37 The Agents tab says that a file has a different note, and Update note replaces only that note")
        func updatesADifferentNote() async throws {
            let home = try makeHome(NoteBlock.adding("Old note", to: own) + "After\n")
            defer { try? FileManager.default.removeItem(at: home) }
            let files = NoteInstaller(home: home).globalFiles
            let note = AgentGuide.globalNote(root: AppPaths.root.path)
            try write(NoteBlock.adding(note, to: own), to: files[1])
            let before = try content(of: files)
            let panel = try await Panel()
            defer { close(panel) }

            await show(AgentSettings(home: home, isLocked: false), in: panel)
            try #require(await panel.waits { isEnabled(buttons("Update note", in: panel)) }, "The window does not offer Update note")
            #expect(buttons("Update note", in: panel).count == 1, "The file with the current note has the button too")
            #expect(buttons("Remove note", in: panel).count == 2, "The person cannot remove each note")
            #expect(buttons("Add note", in: panel).isEmpty)
            #expect(shows("Has a different note", in: panel) && shows("Has the note", in: panel))
            #expect(try content(of: files) == before, "The app changes a file before the click")

            #expect(Panel.ask(try #require(buttons("Update note", in: panel).first), "accessibilityPerformPress"))
            #expect(await panel.waits { buttons("Update note", in: panel).isEmpty && buttons("Remove note", in: panel).count == 2 })
            #expect(!shows("Has a different note", in: panel))
            #expect(try String(decoding: content(of: files)[0].content, as: UTF8.self) == NoteBlock.adding(note, to: own) + "After\n")
            #expect(try content(of: files)[1] == before[1], "The click changes the other file")
        }

        @Test("T14-37 The person can remove a different note")
        func removesADifferentNote() async throws {
            let home = try makeHome(NoteBlock.adding("Old note", to: own))
            defer { try? FileManager.default.removeItem(at: home) }
            let files = NoteInstaller(home: home).globalFiles
            let before = try content(of: files)
            let panel = try await Panel()
            defer { close(panel) }

            await show(AgentSettings(home: home, isLocked: false), in: panel)
            try #require(await panel.waits { buttons("Update note", in: panel).count == 2 })
            try #require(buttons("Remove note", in: panel).count == 2)
            #expect(Panel.ask(buttons("Remove note", in: panel)[0], "accessibilityPerformPress"))
            #expect(await panel.waits { buttons("Add note", in: panel).count == 1 })
            #expect(try String(decoding: content(of: files)[0].content, as: UTF8.self) == own)
            #expect(try content(of: files)[1] == before[1], "The click changes the other file")
        }

        @Test("T14-37 The current note is not a different note, with and without a last line break in the text of the person",
              arguments: [own, "Keep this.", ""])
        func currentNote(text: String) async throws {
            let home = try makeHome(NoteBlock.adding(AgentGuide.globalNote(root: AppPaths.root.path), to: text))
            defer { try? FileManager.default.removeItem(at: home) }
            let panel = try await Panel()
            defer { close(panel) }

            await show(AgentSettings(home: home, isLocked: false), in: panel)
            try #require(await panel.waits { buttons("Remove note", in: panel).count == 2 })
            #expect(buttons("Update note", in: panel).isEmpty)
            #expect(shows("Has the note", in: panel) && !shows("Has a different note", in: panel))
        }

        @Test("T14-37 The Project settings offer Update note for the note of a different Project")
        func noteOfADifferentProject() async throws {
            let repository = try makeHome(nil)
            defer { try? FileManager.default.removeItem(at: repository) }
            let file = repository.appending(path: "CLAUDE.md")
            let otherProject = BoardProject(id: "other-project", name: "Other")
            try write(NoteBlock.adding(AgentGuide.repositoryNote(root: AppPaths.root.path, project: otherProject), to: own), to: file)
            let panel = try await Panel()
            defer { close(panel) }

            try await load(repository, in: panel)
            await show(ProjectSettingsSheet(id: key.project), in: panel)
            try #require(await panel.waits { buttons("Update note", in: panel).count == 1 }, "The window does not offer Update note")
            #expect(!isEnabled(buttons("Update note", in: panel)) && !isEnabled(buttons("Remove note", in: panel)), "A test can change the file")

            await show(ProjectSettingsSheet(id: key.project, isLocked: false), in: panel)
            try #require(await panel.waits { isEnabled(buttons("Update note", in: panel)) })
            #expect(shows("Has a different note", in: panel))
            #expect(Panel.ask(try #require(buttons("Update note", in: panel).first), "accessibilityPerformPress"))
            #expect(await panel.waits { buttons("Update note", in: panel).isEmpty && buttons("Remove note", in: panel).count == 1 })
            let project = try #require(panel.model.projects.first)
            let note = AgentGuide.repositoryNote(root: AppPaths.root.path, project: project)
            #expect(try String(decoding: content(of: [file])[0].content, as: UTF8.self) == NoteBlock.adding(note, to: own))
        }

        private func load(_ repository: URL?, statuses: [String] = [], in panel: Panel) async throws {
            var lines = ["---", "name: Home"]
            if let repository { lines.append("repository: \(repository.path)") }
            if !statuses.isEmpty { lines += ["statuses:"] + statuses.map { $0.contains("|") ? "  - \($0)" : "  - \($0) | blue" } }
            try panel.write(file: (lines + ["---", ""]).joined(separator: "\n"), to: "project.md")
            await panel.model.reload()
            try #require(panel.model.projects.first?.repository == repository?.path)
        }

        private func showSettings(height: Double, state: WindowState, in panel: Panel) async -> NSHostingController<AnyView> {
            let sheet = ProjectSettingsSheet(id: key.project, isLocked: false).environment(panel.model).environment(state)
            let controller = NSHostingController(rootView: AnyView(sheet))
            controller.sizingOptions = []
            panel.window.contentViewController = controller
            panel.app.setAccessibility(true)
            await resize(to: height, panel)
            return controller
        }

        private func resize(to height: Double, _ panel: Panel) async {
            panel.window.setContentSize(NSSize(width: 560, height: height))
            panel.window.contentView?.layoutSubtreeIfNeeded()
            await panel.settle()
        }

        private func height(of controller: NSHostingController<AnyView>, offered: Double) -> Double {
            controller.sizeThatFits(in: NSSize(width: 560, height: offered)).height
        }

        private func scrollViews(in view: NSView?) -> [NSScrollView] {
            guard let view else { return [] }
            return [view as? NSScrollView].compactMap(\.self) + view.subviews.flatMap(scrollViews)
        }

        private func hiddenHeight(of scroll: NSScrollView) -> Double {
            (scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height
        }

        private func contentScroll(in panel: Panel) -> NSScrollView? {
            scrollViews(in: panel.window.contentView).first { scroll in
                fields(in: scroll).contains { $0.stringValue == "Home" }
            }
        }

        private func fields(in view: NSView) -> [NSTextField] {
            [view as? NSTextField].compactMap(\.self) + view.subviews.flatMap(fields)
        }

        private func expectVisible(_ name: String, outside scroll: NSScrollView?, in panel: Panel) throws {
            let button = try #require(buttons(name, in: panel).first, "The sheet has no button \(name)")
            let place = try #require(button.value(forKey: "accessibilityFrame") as? NSRect)
            let content = try #require(panel.window.contentView)
            let sheet = panel.window.convertToScreen(content.convert(content.bounds, to: nil))
            #expect(place.height > 10 && sheet.contains(place), "\(name) is not visible")
            guard let scroll else { return }
            let scrolls = panel.window.convertToScreen(scroll.convert(scroll.bounds, to: nil))
            #expect(!scrolls.insetBy(dx: 1, dy: 1).intersects(place), "\(name) is in the part that scrolls")
        }

        @Test("T14-35 The full Project settings scroll in a height of 600 points, and the buttons at the bottom stay visible", arguments: [false, true])
        func fullSettingsInASmallHeight(hasQuestion: Bool) async throws {
            let repository = try makeHome(nil)
            defer { try? FileManager.default.removeItem(at: repository) }
            for name in ["AGENTS.md", "CLAUDE.md"] {
                let file = repository.appending(path: name)
                try write(own, to: file)
                try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
            }
            let panel = try await Panel()
            defer { close(panel) }
            try await load(repository, statuses: ["To Do"] + (2...8).map { "Status \($0)" }, in: panel)
            try #require(panel.model.projects.first?.statuses.count == 8)
            let state = WindowState()
            let controller = await showSettings(height: 600, state: state, in: panel)

            try #require(await panel.waits { buttons("Add note", in: panel).count == 2 && isEnabled(buttons("Add note", in: panel)) })
            #expect(Panel.ask(buttons("Add note", in: panel)[0], "accessibilityPerformPress"))
            try #require(await panel.waits { shows("The note was not added", in: panel) })
            if hasQuestion {
                let isStarted = state.statusRemoval.start(panel.model.statusID(of: "To Do", in: key.project))
                try #require(isStarted)
                state.statusRemoval.finishCheck(asks: true)
            }
            await resize(to: 600, panel)
            try #require((state.statusRemoval.question != nil) == hasQuestion)

            #expect(height(of: controller, offered: 600) <= 600, "The sheet does not fit")
            let scroll = contentScroll(in: panel)
            #expect(scroll != nil, "The content does not scroll")
            let names = ["Done"] + (hasQuestion ? ["Cancel", "Remove status"] : [])
            for name in names { try expectVisible(name, outside: scroll, in: panel) }
            guard let scroll else { return }
            #expect(hiddenHeight(of: scroll) > 1, "All content shows, so this test proves nothing")
            scroll.contentView.scroll(to: NSPoint(x: 0, y: hiddenHeight(of: scroll)))
            scroll.reflectScrolledClipView(scroll.contentView)
            await panel.settle()
            #expect(abs(scroll.contentView.bounds.minY - hiddenHeight(of: scroll)) < 1, "The content does not scroll to its end")
            for name in names { try expectVisible(name, outside: scroll, in: panel) }
        }

        @Test("T14-35 Project settings with little content keep their natural height and hide nothing")
        func smallSettings() async throws {
            let panel = try await Panel()
            defer { close(panel) }
            try await load(nil, in: panel)
            let controller = await showSettings(height: 600, state: WindowState(), in: panel)

            let natural = height(of: controller, offered: 600)
            #expect((200...500).contains(natural), "The height is \(natural)")
            #expect(abs(height(of: controller, offered: 2000) - natural) < 1, "The sheet takes more height than it needs")
            await resize(to: natural, panel)
            #expect(abs(height(of: controller, offered: natural) - natural) < 1)
            #expect(scrollViews(in: panel.window.contentView).allSatisfy { hiddenHeight(of: $0) < 1 }, "A part of the content is hidden")
            try expectVisible("Done", outside: contentScroll(in: panel), in: panel)
        }

        private func text(with state: NoteState) -> String {
            switch state {
            case .missing: own
            case .different: NoteBlock.adding("Old note", to: own)
            case .current: NoteBlock.adding(AgentGuide.globalNote(root: AppPaths.root.path), to: own)
            }
        }

        private func shownState(of file: String, in panel: Panel) -> NoteState? {
            func has(_ name: String) -> Bool { buttons(name, in: panel).contains { Panel.text($0, "Label")?.contains(file) == true } }
            return has("Update note") ? .different : has("Remove note") ? .current : has("Add note") ? .missing : nil
        }

        @Test("T14-41 A click on a button with an old state changes nothing, and the window shows the new state", arguments: OldButton.all)
        private func oldButton(_ old: OldButton) async throws {
            _ = try #require(TestApplication.start())
            let home = try makeHome(text(with: old.state))
            defer { try? FileManager.default.removeItem(at: home) }
            let files = NoteInstaller(home: home).globalFiles
            let panel = try await Panel()
            defer { close(panel) }

            await show(AgentSettings(home: home, isLocked: false), in: panel)
            try #require(await panel.waits { isEnabled(buttons(old.name, in: panel)) })
            try write(text(with: old.newState), to: files[0])
            let before = try content(of: files)
            try #require(shownState(of: ".claude", in: panel) == old.state, "The window knows the new state before the click")
            let button = try #require(buttons(old.name, in: panel).first { Panel.text($0, "Label")?.contains(".claude") == true })
            #expect(Panel.ask(button, "accessibilityPerformPress"))

            #expect(await panel.waits { shownState(of: ".claude", in: panel) == old.newState }, "The window does not show the new state")
            #expect(shownState(of: ".codex", in: panel) == old.state)
            #expect(try content(of: files) == before, "The click changes a file")
        }

        @Test("T14-42 The Agents tab shows the state of a note with CRLF and of two notes")
        func stateOfCRLFAndTwoNotes() async throws {
            _ = try #require(TestApplication.start())
            let home = try makeHome(text(with: .current).replacingOccurrences(of: "\n", with: "\r\n"))
            defer { try? FileManager.default.removeItem(at: home) }
            let note = NoteBlock.adding(AgentGuide.globalNote(root: AppPaths.root.path), to: "")
            try write(own + note + note, to: NoteInstaller(home: home).globalFiles[1])
            let panel = try await Panel()
            defer { close(panel) }

            await show(AgentSettings(home: home, isLocked: false), in: panel)
            try #require(await panel.waits { buttons("Remove note", in: panel).count == 2 })
            #expect(shownState(of: ".claude", in: panel) == .current)
            #expect(shownState(of: ".codex", in: panel) == .different)
            #expect(shows("Has the note", in: panel) && shows("Has a different note", in: panel))
        }

        private func focusedField(in panel: Panel) -> NSTextField? {
            (panel.window.firstResponder as? NSTextView)?.delegate as? NSTextField
        }

        private func isFullyVisible(_ field: NSTextField, in scroll: NSScrollView) -> Bool {
            let frame = field.convert(field.bounds, to: nil)
            let box = frame.insetBy(dx: 0, dy: min(0, (frame.height - 30) / 2))
            return frame.height > 10 && scroll.contentView.convert(scroll.contentView.bounds, to: nil).contains(box)
        }

        @Test("T14-39 Tab and Shift-Tab in long Project settings always show the field with the cursor", arguments: [Key.tab, .shiftTab], [300.0, 500.0])
        func focusScrolls(key pressed: Key, height: Double) async throws {
            let panel = try await Panel()
            defer { close(panel) }
            let names = ["To Do"] + (2...20).map { "Status \($0)" }
            try await load(nil, statuses: names, in: panel)
            _ = await showSettings(height: height, state: WindowState(), in: panel)
            let scroll = try #require(contentScroll(in: panel))
            try #require(hiddenHeight(of: scroll) > height, "Too much content shows, so this test proves nothing")
            try panel.moveFocus(to: try #require(fields(in: scroll).first { $0.stringValue == "Home" }))
            await panel.settle()

            let order = names + ["", "Home"]
            for name in pressed == .tab ? order : order.dropLast().reversed() + ["Home"] {
                try await panel.press(pressed)
                let isWrap = name == (pressed == .tab ? "Home" : "")
                if isWrap, focusedField(in: panel) == nil { try await panel.press(pressed) }
                let field = try #require(focusedField(in: panel), "The focus is not in a field")
                try #require(field.stringValue == name)
                try #require(await panel.waits(upTo: .seconds(3)) { isFullyVisible(field, in: scroll) }, "The field \(name.isEmpty ? "New status" : name) is hidden")
            }
        }

        @Test("T14-39 A changed name and typing keep the field with the cursor visible")
        func typingAfterTabShowsTheField() async throws {
            let panel = try await Panel()
            defer { close(panel) }
            try await load(nil, statuses: ["To Do"] + (2...20).map { "Status \($0)" }, in: panel)
            _ = await showSettings(height: 400, state: WindowState(), in: panel)
            let scroll = try #require(contentScroll(in: panel))
            try panel.moveFocus(to: try #require(fields(in: scroll).first { $0.stringValue == "Home" }))
            await panel.settle()

            for index in 0..<20 {
                try await panel.press(.tab)
                let field = try #require(focusedField(in: panel), "The focus is not in a field")
                let editor = try #require(panel.window.firstResponder as? NSTextView)
                editor.selectAll(nil)
                editor.type("New \(index)")
                await panel.settle()
                try #require(await panel.waits(upTo: .seconds(3)) { isFullyVisible(field, in: scroll) }, "The field New \(index) is hidden")
            }
            try await panel.press(.tab)
            #expect(await panel.waits { panel.model.projects.first?.statuses.map(\.name) == (0..<20).map { "New \($0)" } })
            let last = try #require(focusedField(in: panel))
            #expect(last.stringValue.isEmpty && isFullyVisible(last, in: scroll))
        }

        private func element(_ role: String?, _ text: String, in panel: Panel) -> NSObject? {
            guard let content = panel.window.contentView else { return nil }
            return Panel.elements(in: content).first { element in
                (role == nil || Panel.text(element, "Role") == role)
                    && ["Label", "Value", "Title"].contains { Panel.text(element, $0)?.contains(text) == true }
            }
        }

        private func showsFully(_ text: String, inScroll: Bool, in panel: Panel) -> Bool {
            guard let place = element(nil, text, in: panel)?.value(forKey: "accessibilityFrame") as? NSRect,
                  let content = panel.window.contentView, let scroll = contentScroll(in: panel) else { return false }
            let sheet = panel.window.convertToScreen(content.convert(content.bounds, to: nil))
            let scrolls = panel.window.convertToScreen(scroll.convert(scroll.bounds, to: nil))
            let isInPlace = inScroll ? scrolls.contains(place) : !scrolls.insetBy(dx: 1, dy: 1).intersects(place)
            return place.height > 10 && sheet.contains(place) && isInPlace
        }

        private func moveFocus(toFieldWith text: String, in panel: Panel) async throws -> NSScrollView {
            let scroll = try #require(contentScroll(in: panel))
            try panel.moveFocus(to: try #require(fields(in: scroll).first { $0.stringValue == text }))
            await panel.settle()
            try #require(focusedField(in: panel)?.stringValue == text)
            return scroll
        }

        @Test("T14-44 The error for Closed of the last open Status shows above Done while the cursor is in the Project name", arguments: [300.0, 500.0])
        func errorOfClosedShows(height: Double) async throws {
            let panel = try await Panel()
            defer { close(panel) }
            try await load(nil, statuses: (1...19).map { "Status \($0) | blue | closed" } + ["To Do"], in: panel)
            _ = await showSettings(height: height, state: WindowState(), in: panel)
            let scroll = try await moveFocus(toFieldWith: "Home", in: panel)
            try #require(hiddenHeight(of: scroll) > height, "Too much content shows, so this test proves nothing")
            scroll.contentView.scroll(to: NSPoint(x: 0, y: hiddenHeight(of: scroll)))
            scroll.reflectScrolledClipView(scroll.contentView)
            await panel.settle()

            let closed = try #require(element("AXCheckBox", "To Do is closed", in: panel))
            #expect(Panel.ask(closed, "accessibilityPerformPress"))

            let message = try #require(StatusError.lastOpen.errorDescription)
            #expect(await panel.waits(upTo: .seconds(3)) { showsFully(message, inScroll: false, in: panel) }, "The error is hidden, or it is in the part that scrolls")
            await panel.settle()
            #expect(showsFully(message, inScroll: false, in: panel), "The error goes away")
            #expect(focusedField(in: panel)?.stringValue == "Home")
            try expectVisible("Done", outside: scroll, in: panel)
        }

        @Test("T14-44 The error for a name that exists and the field with the cursor both show after Tab and Shift-Tab",
              arguments: [Key.tab, .shiftTab], [300.0, 500.0])
        func errorOfANameShows(key pressed: Key, height: Double) async throws {
            let message = try #require(StatusError.duplicateName.errorDescription)
            for name in ["Status 2", "Status 6", "Status 19"] {
                let panel = try await Panel()
                defer { close(panel) }
                try await load(nil, statuses: ["To Do"] + (2...20).map { "Status \($0)" }, in: panel)
                _ = await showSettings(height: height, state: WindowState(), in: panel)
                let scroll = try await moveFocus(toFieldWith: name, in: panel)
                let editor = try #require(panel.window.firstResponder as? NSTextView)
                editor.selectAll(nil)
                editor.type("To Do")
                await panel.settle()

                for step in 1...3 where step == 1 || name == "Status 6" {
                    try await panel.press(pressed)
                    let field = try #require(focusedField(in: panel), "The focus is not in a field")
                    try #require(await panel.waits(upTo: .seconds(3)) {
                        showsFully(message, inScroll: false, in: panel) && isFullyVisible(field, in: scroll)
                    }, "Step \(step) after \(name): error \(showsFully(message, inScroll: false, in: panel)), field \(isFullyVisible(field, in: scroll))")
                }
                await panel.settle()
                let field = try #require(focusedField(in: panel))
                #expect(showsFully(message, inScroll: false, in: panel) && isFullyVisible(field, in: scroll), "The error or the field goes away")
                try expectVisible("Done", outside: scroll, in: panel)
            }
        }

        @Test("T14-44 The error of an Agent note shows at its note while the cursor is in a field far away, and Tab shows the field again",
              arguments: [300.0, 500.0])
        func errorOfANoteShows(height: Double) async throws {
            let repository = try makeHome(nil)
            defer { try? FileManager.default.removeItem(at: repository) }
            let file = repository.appending(path: "AGENTS.md")
            try write(own, to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
            let panel = try await Panel()
            defer { close(panel) }
            try await load(repository, statuses: ["To Do"] + (2...20).map { "Status \($0)" }, in: panel)
            _ = await showSettings(height: height, state: WindowState(), in: panel)
            try #require(await panel.waits { isEnabled(buttons("Add note", in: panel)) })
            let message = "The note was not added"

            for click in 1...2 {
                let name = click == 1 ? "Status 18" : "Status 19"
                let scroll = try await moveFocus(toFieldWith: name, in: panel)
                let field = try #require(focusedField(in: panel))
                try #require(await panel.waits { isFullyVisible(field, in: scroll) && !showsFully(message, inScroll: true, in: panel) })
                #expect(Panel.ask(try #require(buttons("Add note", in: panel).first), "accessibilityPerformPress"))

                #expect(await panel.waits(upTo: .seconds(3)) { showsFully(message, inScroll: true, in: panel) }, "The error is hidden after click \(click)")
                for _ in 0..<5 { await panel.settle() }
                #expect(showsFully(message, inScroll: true, in: panel), "The error goes away after click \(click)")
                #expect(focusedField(in: panel)?.stringValue == name, "The click takes the cursor away")

                try await panel.press(.tab)
                let next = try #require(focusedField(in: panel), "The focus is not in a field")
                #expect(next.stringValue == "Status \(click + 18)")
                #expect(await panel.waits(upTo: .seconds(3)) { isFullyVisible(next, in: scroll) }, "The next field is hidden after click \(click)")
            }
        }

        @Test("T14-44 An error and the question for a remove do not hide the buttons", arguments: [1, 8], [300.0, 500.0])
        func errorAndQuestionKeepTheButtons(length: Int, height: Double) async throws {
            let panel = try await Panel()
            defer { close(panel) }
            try await load(nil, statuses: ["To Do"] + (2...20).map { "Status \($0)" }, in: panel)
            let state = WindowState()
            let controller = await showSettings(height: height, state: state, in: panel)
            let message = Array(repeating: "The Status stays, because a Task cannot be saved.", count: length).joined(separator: " ")

            for hasQuestion in [false, true] {
                panel.model.actionError = message
                if hasQuestion {
                    let isStarted = state.statusRemoval.start(panel.model.statusID(of: "To Do", in: key.project))
                    try #require(isStarted)
                    state.statusRemoval.finishCheck(asks: true)
                }
                await resize(to: height, panel)
                try #require((state.statusRemoval.question != nil) == hasQuestion)

                #expect(self.height(of: controller, offered: height) <= height, "The sheet does not fit")
                let scroll = try #require(contentScroll(in: panel))
                for name in ["Done"] + (hasQuestion ? ["Cancel", "Remove status"] : []) {
                    try expectVisible(name, outside: scroll, in: panel)
                }
                #expect(element(nil, message, in: panel) != nil, "The error does not show")
                if length == 1 || height == 500 {
                    #expect(await panel.waits(upTo: .seconds(3)) { showsFully(message, inScroll: false, in: panel) }, "The error is not fully visible above Done")
                }
                #expect(scroll.contentView.bounds.height >= 48, "No field fits in the part that scrolls: \(scroll.contentView.bounds.height)")
            }
        }

        @Test("T14-15 A test never uses the real home folder, and the start of the app changes no global file")
        func startChangesNoGlobalFile() async throws {
            _ = try #require(TestApplication.start())
            let home = AppPaths.home.standardizedFileURL.path
            try #require(home != URL.homeDirectory.path && !home.hasPrefix(URL.homeDirectory.path + "/"))
            let files = NoteInstaller(home: AppPaths.home).globalFiles
            try #require(!files.contains { FileManager.default.fileExists(atPath: $0.path) })
            defer { for file in files { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) } }
            for file in files { try write(own, to: file) }
            let before = try content(of: files)

            let delegate = AppDelegate()
            let panel = try await Panel(showsBoard: true, delegate: delegate)
            defer { panel.close() }
            await panel.settle()

            #expect(try content(of: files) == before)
        }
    }
}
