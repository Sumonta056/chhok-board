import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import Foundation
import Synchronization
import Testing

extension ViewTests {
    @Suite(.serialized, .timeLimit(.minutes(2))) struct AttachmentViewTests {
        private nonisolated enum Work: String, CaseIterable, CustomTestStringConvertible {
            case copy, remove, undo

            var testDescription: String { rawValue }
        }

        @Test("T11-31 The app asks about an attachment when the disk does not answer during the work", arguments: Work.allCases)
        private func quitWithoutTheDisk(_ work: Work) async throws {
            _ = try #require(TestApplication.start())
            let trash = ViewTrash()
            try trash.replaceSystemTrash(below: AppPaths.root)
            defer { ViewTrash.bringBackSystemTrash() }
            let delegate = AppDelegate()
            let panel = try await Panel(delegate: delegate)
            defer { panel.close() }
            let model = delegate.model
            try #require(await model.attach(Data("a".utf8), named: "a.png", to: key) != nil)
            var undo: (@MainActor @Sendable () async -> Void)?
            if work == .undo {
                await model.removeAttachment("a.png", from: key)
                undo = try #require(model.notice?.undo)
            }

            let gate = DispatchSemaphore(value: 0)
            let isBusy = Mutex(false)
            Task { await model.disk.stop(until: gate) { isBusy.withLock { $0 = true } } }
            try #require(await panel.waits { isBusy.withLock { $0 } })
            let running = Task {
                switch work {
                case .copy: _ = await model.attach(Data("b".utf8), named: "b.png", to: key)
                case .remove: await model.removeAttachment("a.png", from: key)
                case .undo: await undo?()
                }
            }
            await panel.settle()
            let closes = try await panel.quit(delegate, answer: "Keep open")
            let texts = panel.app.alertTexts
            gate.signal()
            await running.value

            #expect(!closes)
            #expect(panel.app.alerts == 1, "The app does not ask")
            #expect(texts.contains { $0.hasSuffix("?") && $0.lowercased().contains("attachment") }, "\(texts)")
            #expect(!model.hasUnfinishedWork)
            let names = try await BoardDisk(root: AppPaths.root).load().attachments[key]?.map(\.name) ?? []
            #expect(names == [.copy: ["a.png", "b.png"], .remove: [], .undo: ["a.png"]][work])
        }

        private nonisolated enum Way: String, CaseIterable, CustomTestStringConvertible {
            case paste, drop, dropOnText

            var testDescription: String { rawValue }
        }

        @Test("T11-62 A pasted or dropped file is stored, but not while a sheet is open", arguments: Way.allCases, [false, true])
        private func fileDuringASheet(way: Way, hasSheet: Bool) async throws {
            _ = try #require(TestApplication.start())
            let delegate = AppDelegate()
            let panel = try await Panel(delegate: delegate)
            let folder = FileManager.default.temporaryDirectory.appending(path: "ChhokBoardTests-\(UUID().uuidString)")
            defer {
                panel.window.openSheet = nil
                panel.window.identifier = nil
                panel.close()
                try? FileManager.default.removeItem(at: folder)
            }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: "plan.pdf")
            try Data("plan".utf8).write(to: url)
            let item = NSPasteboardItem()
            item.setString(url.absoluteString, forType: .fileURL)
            panel.model.openTask = key
            panel.window.identifier = NSUserInterfaceItemIdentifier("main")
            try #require(NSApp.windows.contains { $0 === panel.window })
            let title = try panel.view(of: .title)
            try panel.moveFocus(to: way == .dropOnText ? title : panel.view(of: .description))
            await panel.settle()
            if hasSheet { panel.window.openSheet = NSPanel() }
            try #require(AttachmentPaste.hasSheet == hasSheet)

            if way == .paste {
                let clipboard = try FakeClipboard(item)
                defer { clipboard.end() }
                let menuItem = NSMenuItem(title: "Paste", action: #selector(AppDelegate.paste), keyEquivalent: "")
                #expect(delegate.validateMenuItem(menuItem) == !hasSheet)
                delegate.paste(nil)
            } else {
                let drag = try FakeDrag(item, over: title)
                defer { drag.end() }
                try drag.drop()
            }
            if !hasSheet { _ = await panel.waits { panel.model.attachments[key]?.isEmpty == false } }
            await panel.settle()
            await panel.model.reload()
            #expect(panel.model.attachments[key, default: []].map(\.name) == (hasSheet ? [] : ["plan.pdf"]))
        }

        @Test("T11-35 An open panel shows the empty item of the file and does not change the file", arguments: [false, true])
        func openPanelKeepsTheFile(opensAfterTheChange: Bool) async throws {
            let panel = try await Panel(showsBoard: true)
            defer { panel.close() }
            if opensAfterTheChange {
                panel.model.openTask = nil
                #expect(await panel.waits { panel.checklistFields.isEmpty && panel.text(of: .title) == nil })
            }
            try panel.write(file: "---\ntitle: Alpha beta\nstatus: To Do\nchecklist:\n  - \"[ ] One\"\n  - \"[ ] \"\n---\n\n\(start)")
            let before = try panel.file()
            await panel.model.reload()
            if opensAfterTheChange { panel.model.openTask = key }
            try #require(panel.model.tasks[key]?.checklist.count == 2)
            _ = await panel.waits { !panel.checklistFields.isEmpty }
            await panel.settle()
            #expect(panel.checklistFields.map(\.string) == ["One", ""], "The empty item does not show")
            #expect(!panel.model.hasUnsavedEdits)
            await panel.model.flush()
            await panel.settle()
            #expect(try panel.file() == before)
            #expect(panel.checklistFields.map(\.string) == ["One", ""], "The empty item does not show")
        }

        @Test("T11-42 Add an item puts the cursor in the empty last item and adds no second one", arguments: [false, true])
        func addItemGoesToTheEmptyItem(hasItems: Bool) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            let title = try panel.view(of: .title)
            if hasItems {
                try panel.write(file: "---\ntitle: Alpha beta\nstatus: To Do\nchecklist:\n  - \"[ ] One\"\n---\n\n\(start)")
                await panel.model.reload()
                await panel.settle()
            }
            let count = hasItems ? 2 : 1
            try #require(panel.checklistFields.count == count - 1)
            try panel.pressButton("Add an item")
            await panel.settle()
            try #require(panel.checklistFields.count == count)
            let empty = try #require(panel.checklistFields.first { $0.string.isEmpty })
            #expect(panel.window.firstResponder === empty)

            for _ in 0..<2 {
                try panel.moveFocus(to: title)
                await panel.settle()
                try #require(panel.window.firstResponder === title)
                try panel.pressButton("Add an item")
                await panel.settle()
                #expect(panel.window.firstResponder === empty, "The cursor is not in the empty item")
                #expect(panel.checklistFields.count == count, "There is a second empty item")
            }
            #expect(!panel.model.hasUnsavedEdits)
        }
    }
}

private extension BoardDisk {
    func stop(until gate: DispatchSemaphore, isBusy: @Sendable () -> Void) {
        isBusy()
        _ = gate.wait(timeout: .now() + 30)
    }
}
