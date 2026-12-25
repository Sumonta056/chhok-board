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

    func replaceAll(with reminders: [Reminder]) async { plans.append(reminders) }

    func askForPermission() async {
        questions += 1
        if state == .notAsked { state = answer }
    }

    func permission() async -> ReminderPermission { state }

    var lastDays: [String]? {
        plans.last?.map { Day($0.date, calendar: .current).text }
    }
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
    }
}
