import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import SwiftUI
import Testing

private let own = "# My rules\n\nKeep this.\n"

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
