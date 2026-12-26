import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import Testing

private final class EmptyCenter: ReminderCenter {
    func pending() async -> [String: Reminder?] { [:] }
    func change(removing ids: [String], adding reminders: [Reminder]) async {}
    func askForPermission() async {}
    func permission() async -> ReminderPermission { .on }
}

extension ViewTests {
    @Suite(.serialized, .timeLimit(.minutes(2))) struct HistoryQuitTests {
        @Test("T10-10 The app keeps no history in the folder of a test")
        func noHistoryInATest() throws {
            _ = try #require(TestApplication.start())
            #expect(AppDelegate().model.history == nil)
        }

        @Test("T10-46 The app asks before it closes when git cannot keep the version, and it closes without a question after git works",
              arguments: ["Keep open", "Close"])
        func quitWhileGitFails(_ answer: String) async throws {
            _ = try #require(TestApplication.start())
            let folder = FileManager.default.temporaryDirectory.appending(path: "ChhokBoardTests-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let program = folder.appending(path: "git"), fail = folder.appending(path: "fail")
            try Data("#!/bin/sh\nif [ -e \"${0%/*}/fail\" ]; then echo \"fatal: no git today\" >&2; exit 128; fi\nexec /usr/bin/git \"$@\"\n".utf8).write(to: program)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
            try Data().write(to: fail)

            let delegate = AppDelegate()
            let panel = try await Panel(delegate: delegate)
            defer { panel.close() }
            delegate.model.history = GitHistory(root: AppPaths.root, git: program)
            delegate.model.edit(key) { $0.description = "Mine\n" }
            try panel.write("Theirs\n")
            await delegate.model.flush()
            try #require(delegate.model.conflicts[key]?.fields == [.description])

            #expect(try await panel.quit(delegate, answer: answer) == (answer == "Close"))
            #expect(panel.app.alerts == 1, "The app does not ask")
            #expect(panel.app.alertTexts.contains { $0.localizedCaseInsensitiveContains("history") })
            #expect(delegate.model.hasUnfinishedWork)
            try FileManager.default.removeItem(at: fail)
            #expect(try await panel.quit(delegate))
            #expect(panel.app.alerts == 0)
            #expect(!delegate.model.hasUnfinishedWork)
        }

        @Test("T10-68 The question before a quit has the correct title when git cannot keep a version")
        func titleOfTheQuestion() async throws {
            _ = try #require(TestApplication.start())
            let delegate = AppDelegate()
            let panel = try await Panel(delegate: delegate)
            defer { panel.close() }
            delegate.model.history = GitHistory(root: AppPaths.root, git: URL(filePath: "/usr/bin/false"))
            delegate.model.edit(key) { $0.description = "Mine\n" }
            try panel.write("Theirs\n")
            await delegate.model.flush()
            try #require(delegate.model.conflicts[key]?.fields == [.description])

            #expect(try await !panel.quit(delegate, answer: "Keep open"))
            #expect(panel.app.alerts == 1)
            #expect(panel.app.alertTexts.contains("Close before both versions are kept?"))
            #expect(!panel.app.alertTexts.contains("Close without saving?"))
        }

        @Test("T15-37 The question about the history comes at once when git fails, also with a running reminder service")
        func questionComesAtOnce() async throws {
            _ = try #require(TestApplication.start())
            let delegate = AppDelegate()
            delegate.reminders = ReminderService(model: delegate.model, isTest: false, center: { EmptyCenter() })
            let panel = try await Panel(delegate: delegate)
            defer { panel.close() }
            delegate.reminders.start()
            delegate.model.history = GitHistory(root: AppPaths.root, git: URL(filePath: "/usr/bin/false"))
            delegate.model.edit(key) { $0.description = "Mine\n" }
            try panel.write("Theirs\n")
            await delegate.model.flush()
            try #require(delegate.model.conflicts[key]?.fields == [.description])

            let start = ContinuousClock.now
            #expect(try await !panel.quit(delegate, answer: "Keep open"))
            #expect(.now - start < .seconds(3), "The app tries git again and again")
            #expect(panel.app.alertTexts.contains("Close before both versions are kept?"))
        }

        @Test("T10-18 The app asks before it closes when git does not answer during a conflict", arguments: ["Keep open", "Close"])
        func quitWithoutGit(_ answer: String) async throws {
            _ = try #require(TestApplication.start())
            let folder = FileManager.default.temporaryDirectory.appending(path: "ChhokBoardTests-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let program = folder.appending(path: "git"), hold = folder.appending(path: "hold")
            try Data("#!/bin/sh\nn=0\nwhile [ -e \"${0%/*}/hold\" ] && [ $n -lt 600 ]; do sleep 0.05; n=$((n + 1)); done\nexec /usr/bin/git \"$@\"\n".utf8).write(to: program)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
            try Data().write(to: hold)

            let delegate = AppDelegate()
            let panel = try await Panel(delegate: delegate)
            defer { panel.close() }
            delegate.model.history = GitHistory(root: AppPaths.root, git: program)
            delegate.model.edit(key) { $0.description = "Mine\n" }
            try panel.write("Theirs\n")
            await delegate.model.flush()
            try #require(delegate.model.conflicts[key]?.fields == [.description])

            #expect(try await panel.quit(delegate, answer: answer) == (answer == "Close"))
            #expect(panel.app.alerts == 1, "The app does not ask")
            #expect(panel.app.alertTexts.contains { $0.localizedCaseInsensitiveContains("history") })
            #expect(!panel.app.alertTexts.contains { $0.contains("Trash") })
            try FileManager.default.removeItem(at: hold)
            #expect(await panel.waits { !delegate.model.hasUnfinishedWork })
            #expect(try await panel.quit(delegate))
            #expect(panel.app.alerts == 0)
        }
    }
}
