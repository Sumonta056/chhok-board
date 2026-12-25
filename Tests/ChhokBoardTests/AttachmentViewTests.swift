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

        @Test("T11-35 An open panel does not change a file with an empty item")
        func openPanelKeepsTheFile() async throws {
            let panel = try await Panel()
            defer { panel.close() }
            try panel.write(file: "---\ntitle: Alpha beta\nstatus: To Do\nchecklist:\n  - \"[ ] One\"\n  - \"[ ] \"\n---\n\n\(start)")
            let before = try panel.file()
            await panel.model.reload()
            await panel.settle()
            try #require(panel.model.tasks[key]?.checklist.count == 2)
            #expect(!panel.model.hasUnsavedEdits)
            await panel.model.flush()
            #expect(try panel.file() == before)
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

private extension Panel {
    var checklistFields: [LiveTextView] {
        var found: [LiveTextView] = []
        var views = window.contentView.map { [$0] } ?? []
        while let view = views.popLast() {
            if let field = view as? LiveTextView, field.accessibilityLabel()?.hasPrefix("Checklist item") == true { found.append(field) }
            views += view.subviews
        }
        return found
    }
}

private extension BoardDisk {
    func stop(until gate: DispatchSemaphore, isBusy: @Sendable () -> Void) {
        isBusy()
        _ = gate.wait(timeout: .now() + 30)
    }
}
