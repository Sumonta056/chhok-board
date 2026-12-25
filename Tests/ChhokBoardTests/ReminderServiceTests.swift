import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import SwiftUI
import Testing

private nonisolated let sentence = "Reminders are off in System Settings"
private nonisolated let settingsButton = "Open System Settings"

private final class FakeCenter: ReminderCenter {
    var plans: [[Reminder]] = []
    var questions = 0
    var state = ReminderPermission.notAsked
    var answer = ReminderPermission.on
    var work: () async -> Void = {}

    func replaceAll(with reminders: [Reminder]) async {
        await work()
        plans.append(reminders)
    }

    func askForPermission() async {
        questions += 1
        if state == .notAsked { state = answer }
    }

    func permission() async -> ReminderPermission { state }

    var lastDays: [String]? {
        plans.last?.map { Day($0.date, calendar: .current).text }
    }
}

private nonisolated enum DatePicker: String, CaseIterable, CustomTestStringConvertible {
    case dueDate, reminder

    var testDescription: String { rawValue }
    var elements: NSDatePicker.ElementFlags { self == .dueDate ? .yearMonthDay : .hourMinute }
    var step: TimeInterval { self == .dueDate ? 86_400 : 3_600 }
}

private nonisolated enum LastChange: String, CaseIterable, CustomTestStringConvertible {
    case close, removeTheDate, trash, removedByAnAgent, none

    var testDescription: String { rawValue }
}

private struct ReminderHost: View {
    let model: BoardModel
    let service: ReminderService

    var body: some View {
        if let task = model.tasks[key] {
            TaskPanel(key: key, task: task)
                .environment(model)
                .environment(service)
        }
    }
}

extension ViewTests {
    @Suite(.serialized, .timeLimit(.minutes(5))) struct ReminderServiceTests {
        private func model(isLoaded: Bool = true) -> BoardModel {
            let root = FileManager.default.temporaryDirectory.appending(path: "ChhokBoardTests-\(UUID().uuidString)")
            let model = BoardModel(disk: BoardDisk(root: root), saveDelay: .seconds(60), changes: { _ in AsyncStream { _ in } })
            model.projects = [BoardProject(id: "home", name: "Home")]
            model.tasks = [key: BoardTask(id: key.id, title: "Buy milk", status: "To Do")]
            model.isStarted = isLoaded
            return model
        }

        private func service(
            _ model: BoardModel, _ center: FakeCenter, delay: Duration = .zero
        ) -> ReminderService {
            ReminderService(model: model, isTest: false, delay: delay, center: { center })
        }

        private func setDue(_ text: String, in model: BoardModel) throws {
            var task = try #require(model.tasks[key])
            task.due = Due(day: try #require(Day(text)), remind: .morning)
            model.tasks[key] = task
        }

        private func waits(_ isReady: () -> Bool) async -> Bool {
            let end = ContinuousClock.now + .seconds(60)
            while !isReady(), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(20)) }
            return isReady()
        }

        private func pause(_ time: Duration = .milliseconds(400)) async throws {
            try await Task.sleep(for: time)
        }

        private func show(_ service: ReminderService, in panel: Panel) async {
            panel.window.contentView = NSHostingView(rootView: ReminderHost(model: panel.model, service: service))
            panel.window.contentView?.layoutSubtreeIfNeeded()
            await panel.settle()
        }

        private func agentWrites(due: String?, in panel: Panel) async throws {
            let line = due.map { "due: \($0)\n" } ?? ""
            try panel.write(file: "---\ntitle: Alpha beta\nstatus: To Do\norder: 1000\n\(line)---\n\n\(start)")
            await panel.model.reload()
            try #require(panel.model.tasks[key]?.due?.day.text == due)
            await panel.settle()
        }

        @Test("T15-09 In test mode the service never makes contact with the notification service")
        func testModeMakesNoContact() async throws {
            _ = try #require(TestApplication.start())
            try #require(AppPaths.isTest)
            let model = model()
            let center = FakeCenter()
            var contacts = 0
            let silent = ReminderService(model: model, delay: .zero, center: {
                contacts += 1
                let center = FakeCenter()
                center.state = .off
                return center
            })
            let active = service(model, center)
            silent.start()
            active.start()

            for day in ["2099-01-01", "2099-02-01"] {
                try setDue(day, in: model)
                await silent.personSetDueDate()
                await silent.updatePermission()
                await active.personSetDueDate()
                #expect(await waits { center.lastDays == [day] }, "The active service did not plan the Reminder")
            }
            #expect(center.questions > 0)
            #expect(contacts == 0)
            #expect(!silent.isOff)
        }

        @Test("T15-09 Outside test mode the service plans at the start, and does not ask for permission")
        func startDoesNotAsk() async throws {
            _ = try #require(TestApplication.start())
            let model = model()
            try setDue("2099-01-01", in: model)
            let center = FakeCenter()
            let service = service(model, center)
            service.start()
            #expect(await waits { center.plans.last?.map(\.id) == ["home/t1"] })
            model.tasks[key] = nil
            #expect(await waits { center.plans.last?.isEmpty == true })
            #expect(center.questions == 0)
        }

        @Test("T15-22 Many changes in a short time give one new plan with the last state")
        func manyChangesGiveOnePlan() async throws {
            _ = try #require(TestApplication.start())
            let model = model()
            try setDue("2099-01-01", in: model)
            let center = FakeCenter()
            let service = service(model, center, delay: .seconds(3))
            service.start()
            try #require(await waits { center.lastDays == ["2099-01-01"] })
            try await pause()
            let count = center.plans.count
            for day in 10..<30 {
                try setDue("2099-03-\(day)", in: model)
                try await pause(.milliseconds(10))
            }
            #expect(await waits { center.plans.count > count })
            #expect(center.lastDays == ["2099-03-29"])
            try await pause(.seconds(4))
            #expect(center.plans.count == count + 1)
        }

        @Test("T15-23 The service makes no plan before the board is loaded, and plans after the load")
        func waitsForTheFirstLoad() async throws {
            _ = try #require(TestApplication.start())
            let panel = try await Panel()
            defer { panel.close() }
            try await agentWrites(due: "2099-01-01", in: panel)
            let model = BoardModel(disk: panel.model.disk, saveDelay: .seconds(60), changes: { _ in AsyncStream { _ in } })
            let center = FakeCenter()
            let service = service(model, center)
            service.start()
            try await pause()
            #expect(center.plans.isEmpty)
            await model.start()
            try #require(model.loadError == nil)
            #expect(await waits { center.lastDays == ["2099-01-01"] })
            #expect(!center.plans.contains([]))
        }

        @Test("T15-23 A change before the end of the first load gives no plan")
        func changeBeforeTheEndOfTheLoad() async throws {
            _ = try #require(TestApplication.start())
            let model = model(isLoaded: false)
            let center = FakeCenter()
            let service = service(model, center)
            service.start()
            try setDue("2099-01-01", in: model)
            try await pause()
            #expect(center.plans.isEmpty)
            model.isStarted = true
            #expect(await waits { center.lastDays == ["2099-01-01"] })
        }

        @Test("T15-23 A first load that fails gives no plan, and the next good load gives one")
        func firstLoadFails() async throws {
            _ = try #require(TestApplication.start())
            let model = model()
            model.tasks = [:]
            model.loadError = "The folder cannot be read"
            let center = FakeCenter()
            let service = service(model, center)
            service.start()
            try await pause()
            #expect(center.plans.isEmpty)
            model.tasks = [key: BoardTask(id: key.id, title: "Buy milk", status: "To Do")]
            try setDue("2099-01-01", in: model)
            model.loadError = nil
            #expect(await waits { center.lastDays == ["2099-01-01"] })
            #expect(!center.plans.contains([]))
        }

        @Test("T15-23 A later load that fails leaves the pending Reminders, and the next good load plans again")
        func laterLoadFails() async throws {
            _ = try #require(TestApplication.start())
            let model = model()
            try setDue("2099-01-01", in: model)
            let center = FakeCenter()
            let service = service(model, center)
            service.start()
            try #require(await waits { center.lastDays == ["2099-01-01"] })
            try await pause()
            let count = center.plans.count
            model.loadError = "The folder cannot be read"
            model.tasks = [:]
            try await pause()
            #expect(center.plans.count == count)
            model.tasks = [key: BoardTask(id: key.id, title: "Buy milk", status: "To Do")]
            try setDue("2099-02-01", in: model)
            model.loadError = nil
            #expect(await waits { center.lastDays == ["2099-02-01"] })
            #expect(!center.plans.contains([]))
        }

        @Test("T15-24 A Due Date of an Agent plans a Reminder without a question, and the Due Date of the person asks")
        func onlyThePersonGetsTheQuestion() async throws {
            let panel = try await Panel()
            defer { panel.close() }
            let center = FakeCenter()
            let service = service(panel.model, center)
            service.start()
            await show(service, in: panel)
            try await agentWrites(due: "2099-01-01", in: panel)
            #expect(await waits { center.lastDays == ["2099-01-01"] })
            try await agentWrites(due: nil, in: panel)
            #expect(await waits { center.lastDays == [] })
            try await pause()
            #expect(center.questions == 0)

            try panel.pressButton("Add a due date")
            #expect(panel.model.tasks[key]?.due != nil)
            #expect(await waits { center.questions > 0 })
        }

        @Test("T15-10 The service knows if notifications are off", arguments: [
            (ReminderPermission.notAsked, false), (.on, false), (.off, true),
        ])
        private func knowsThePermission(state: ReminderPermission, isOff: Bool) async throws {
            _ = try #require(TestApplication.start())
            let center = FakeCenter()
            center.state = state
            let service = service(model(), center)
            await service.updatePermission()
            #expect(service.isOff == isOff)
            #expect(center.questions == 0)
        }

        @Test("T15-10 The service reads the permission at the start and after the question")
        func readsThePermission() async throws {
            _ = try #require(TestApplication.start())
            let denied = FakeCenter()
            denied.state = .off
            let started = service(model(), denied)
            started.start()
            #expect(await waits { started.isOff })

            let asked = FakeCenter()
            asked.answer = .off
            let answered = service(model(), asked)
            answered.start()
            await answered.personSetDueDate()
            #expect(answered.isOff)
        }

        @Test("T15-10 The sentence and the button show below the Reminder only while notifications are off")
        func showsTheSentence() async throws {
            let panel = try await Panel()
            defer { panel.close() }
            let center = FakeCenter()
            center.state = .off
            let service = service(panel.model, center)
            await service.updatePermission()
            await show(service, in: panel)
            #expect(!panel.shownTexts().contains(sentence), "A Task without a Due Date has no Reminder field")

            try await agentWrites(due: "2099-01-01", in: panel)
            #expect(await waits { panel.shownTexts().isSuperset(of: [sentence, settingsButton]) })

            center.state = .on
            await service.updatePermission()
            await panel.settle()
            #expect(await waits { panel.shownTexts().isDisjoint(with: [sentence, settingsButton]) })
            #expect(panel.shownTexts().contains("Reminder"))
        }

        private func picker(_ kind: DatePicker, in view: NSView?) -> NSDatePicker? {
            if let picker = view as? NSDatePicker, picker.datePickerElements == kind.elements { return picker }
            return view?.subviews.lazy.compactMap { self.picker(kind, in: $0) }.first
        }

        private func planned(_ center: FakeCenter) -> [String]? {
            center.plans.last?.map(\.id).sorted()
        }

        @Test("T15-28 When macOS never asked, a new date or time of the person asks, and the open panel does not",
              arguments: DatePicker.allCases)
        private func changedDateAsks(kind: DatePicker) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            try await agentWrites(due: "2099-01-01", in: panel)
            let center = FakeCenter()
            let service = service(panel.model, center)
            service.start()
            await show(service, in: panel)
            #expect(await waits { center.lastDays == ["2099-01-01"] })
            let picker = try #require(picker(kind, in: panel.window.contentView), "The panel does not have this field")
            try #require(panel.window.makeFirstResponder(picker))
            await panel.settle()
            try await pause()
            #expect(center.questions == 0, "The open panel asks")

            let old = panel.model.tasks[key]?.due
            picker.dateValue += kind.step
            try #require(picker.sendAction(picker.action, to: picker.target))
            #expect(panel.model.tasks[key]?.due != old)
            #expect(await waits { center.questions > 0 }, "The change of the person does not ask")
        }

        @Test("T15-28 When the person removes the date, there is no question")
        func removedDateDoesNotAsk() async throws {
            let panel = try await Panel()
            defer { panel.close() }
            try await agentWrites(due: "2099-01-01", in: panel)
            let center = FakeCenter()
            let service = service(panel.model, center)
            service.start()
            await show(service, in: panel)
            #expect(await waits { center.lastDays == ["2099-01-01"] })
            try panel.pressButton("Remove the due date")
            #expect(panel.model.tasks[key]?.due == nil)
            #expect(await waits { center.lastDays == [] })
            try await pause()
            #expect(center.questions == 0)
        }

        @Test("T15-29 The end of the service makes the waiting plan at once, and waits for it")
        func finishMakesTheWaitingPlan() async throws {
            _ = try #require(TestApplication.start())
            let model = model()
            try setDue("2099-01-01", in: model)
            let center = FakeCenter()
            center.work = { try? await Task.sleep(for: .milliseconds(200)) }
            let service = service(model, center, delay: .seconds(600))
            service.start()
            await service.finish()
            #expect(center.lastDays == ["2099-01-01"])

            model.tasks[key]?.status = "Done"
            await service.finish()
            #expect(center.lastDays == [])
            #expect(center.questions == 0)
        }

        @Test("T15-29 A change during a running plan is in the last plan")
        func finishDuringAPlan() async throws {
            _ = try #require(TestApplication.start())
            let model = model()
            try setDue("2099-01-01", in: model)
            let center = FakeCenter()
            var isBusy = false
            center.work = {
                isBusy = true
                try? await Task.sleep(for: .milliseconds(500))
            }
            let service = service(model, center)
            service.start()
            try #require(await waits { isBusy })
            model.tasks[key] = nil
            await service.finish()
            #expect(center.lastDays == [])
        }

        @Test("T15-29 The service still plans when the person keeps the app open")
        func planAfterFinish() async throws {
            _ = try #require(TestApplication.start())
            let model = model()
            try setDue("2099-01-01", in: model)
            let center = FakeCenter()
            let service = service(model, center)
            service.start()
            await service.finish()
            try setDue("2099-02-01", in: model)
            #expect(await waits { center.lastDays == ["2099-02-01"] })
        }

        @Test("T15-29 A board that is not loaded keeps the pending Reminders at the end", arguments: [false, true])
        func finishWithoutABoard(isStarted: Bool) async throws {
            _ = try #require(TestApplication.start())
            let model = model(isLoaded: isStarted)
            model.tasks = [:]
            if isStarted { model.loadError = "The folder cannot be read" }
            let center = FakeCenter()
            let service = service(model, center, delay: .seconds(600))
            service.start()
            await service.finish()
            try await pause()
            #expect(center.plans.isEmpty)
        }

        @Test("T15-29 In test mode the end of the service makes no contact")
        func finishInTestMode() async throws {
            _ = try #require(TestApplication.start())
            let model = model()
            try setDue("2099-01-01", in: model)
            var contacts = 0
            let service = ReminderService(model: model, delay: .seconds(600), center: {
                contacts += 1
                return FakeCenter()
            })
            service.start()
            await service.finish()
            #expect(contacts == 0)
        }

        @Test("T15-29 The app quits with a current plan, after the saves", arguments: LastChange.allCases)
        private func quitWithACurrentPlan(change: LastChange) async throws {
            _ = try #require(TestApplication.start())
            let delegate = AppDelegate()
            let trash = ViewTrash()
            try trash.replaceSystemTrash(below: AppPaths.root)
            defer { ViewTrash.bringBackSystemTrash() }
            let center = FakeCenter()
            delegate.reminders = service(delegate.model, center, delay: .seconds(600))
            let panel = try await Panel(delegate: delegate)
            defer { panel.close() }
            for name in ["t1", "t2"] {
                try panel.write(file: "---\ntitle: \(name)\nstatus: To Do\ndue: 2099-01-01\n---\n", to: "\(name).md")
            }
            await delegate.model.reload()
            try #require(delegate.model.tasks.values.filter { $0.due != nil }.count == 2)
            delegate.reminders.start()
            await delegate.reminders.finish()
            #expect(planned(center) == ["home/t1", "home/t2"])

            var unsaved: [Bool] = []
            center.work = {
                try? await Task.sleep(for: .milliseconds(200))
                unsaved.append(delegate.model.hasUnfinishedWork)
            }
            switch change {
            case .close: delegate.model.setStatus("Done", for: key)
            case .removeTheDate: delegate.model.setDue(nil, for: key)
            case .trash:
                trash.hold()
                Task { await delegate.model.trash(key) }
                try #require(await waits { trash.isBusy })
                Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    trash.release()
                }
            case .removedByAnAgent:
                try panel.remove("t1.md")
                await delegate.model.reload()
            case .none: break
            }
            #expect(try await panel.quit(delegate), "The app does not close")
            #expect(panel.app.alerts == 0)
            #expect(planned(center) == (change == .none ? ["home/t1", "home/t2"] : ["home/t2"]))
            #expect(unsaved.last != true, "The last plan is before the saves")
            #expect(!delegate.model.hasUnfinishedWork)
        }

        @Test("T15-29 The app quits without a question when the notification service does not answer")
        func quitWithoutAnAnswer() async throws {
            _ = try #require(TestApplication.start())
            let delegate = AppDelegate()
            let center = FakeCenter()
            delegate.reminders = service(delegate.model, center, delay: .seconds(600))
            let panel = try await Panel(delegate: delegate)
            defer { panel.close() }
            delegate.reminders.start()
            center.work = { try? await Task.sleep(for: .seconds(30)) }
            delegate.model.setTitle("New title", for: key)
            #expect(try await panel.quit(delegate), "The app does not close")
            #expect(panel.app.alerts == 0)
            #expect(try await panel.fileTasks()[key]?.title == "New title")
        }
    }
}
