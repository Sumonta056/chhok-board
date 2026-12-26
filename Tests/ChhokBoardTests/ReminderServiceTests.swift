import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import SwiftUI
import Testing
import UserNotifications

private nonisolated let sentence = "Reminders are off in System Settings"
private nonisolated let settingsButton = "Open System Settings"

private final class FakeCenter: ReminderCenter {
    var requests: [String: Reminder?] = [:]
    var plans: [[Reminder]] = []
    var reads = 0
    var answers = 0
    var questions = 0
    var silentCall: Call?
    var state = ReminderPermission.notAsked
    var answer = ReminderPermission.on
    var work: () async -> Void = {}
    var changeWork: () async -> Void = {}
    var showed: (Reminder) -> Bool = { _ in false }

    private var silent: [CheckedContinuation<Void, Never>] = []

    enum Call: CaseIterable {
        case pending, change
    }

    func pending() async -> [String: Reminder?] {
        reads += 1
        requests = requests.filter { !($0.value.map(showed) ?? false) }
        let found = requests
        await work()
        await waits(in: .pending)
        answers += 1
        return found
    }

    func change(removing ids: [String], adding reminders: [Reminder]) async {
        await changeWork()
        await waits(in: .change)
        for id in ids { requests[id] = nil }
        for reminder in reminders { requests.updateValue(reminder, forKey: reminder.id) }
        plans.append(last ?? [])
    }

    func answerLate() {
        silent.forEach { $0.resume() }
        silent = []
    }

    private func waits(in call: Call) async {
        guard silentCall == call else { return }
        await withCheckedContinuation { silent.append($0) }
    }

    func askForPermission() async {
        questions += 1
        if state == .notAsked { state = answer }
    }

    func permission() async -> ReminderPermission { state }

    var last: [Reminder]? {
        answers == 0 ? nil : requests.values.compactMap(\.self).sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    var lastDays: [String]? {
        last?.map { Day($0.date, calendar: .current).text }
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
            _ model: BoardModel, _ center: FakeCenter, delay: Duration = .zero, now: @escaping () -> Date = { .now }
        ) -> ReminderService {
            ReminderService(model: model, isTest: false, delay: delay, now: now, center: { center })
        }

        private func reminder(_ id: String = "t1", _ day: String = "2099-01-01") throws -> Reminder {
            Reminder(key: TaskKey(project: "home", id: id), title: "Buy milk", project: "Home", date: try morning(of: day))
        }

        private func morning(of text: String) throws -> Date {
            let day = try #require(Day(text))
            return try #require(Calendar(identifier: .gregorian).date(
                from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 9)
            ))
        }

        private func clock(from date: Date) -> () -> Date {
            let difference = date.timeIntervalSinceNow
            return { .now + difference }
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
            #expect(await waits { center.last?.map(\.id) == ["home/t1"] })
            model.tasks[key] = nil
            #expect(await waits { center.last?.isEmpty == true })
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
            center.requests = ["home/t1": try reminder()]
            let service = service(model, center)
            service.start()
            try await pause()
            #expect(center.plans.isEmpty)
            #expect(center.requests.keys.sorted() == ["home/t1"])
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
            #expect(!panel.shownTextSet().contains(sentence), "A Task without a Due Date has no Reminder field")

            try await agentWrites(due: "2099-01-01", in: panel)
            #expect(await waits { panel.shownTextSet().isSuperset(of: [sentence, settingsButton]) })

            center.state = .on
            await service.updatePermission()
            await panel.settle()
            #expect(await waits { panel.shownTextSet().isDisjoint(with: [sentence, settingsButton]) })
            #expect(panel.shownTextSet().contains("Reminder"))
        }

        private func picker(_ kind: DatePicker, in view: NSView?) -> NSDatePicker? {
            if let picker = view as? NSDatePicker, picker.datePickerElements == kind.elements { return picker }
            return view?.subviews.lazy.compactMap { self.picker(kind, in: $0) }.first
        }

        private func planned(_ center: FakeCenter) -> [String]? {
            center.last?.map(\.id).sorted()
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
            center.requests = ["home/t1": try reminder()]
            let service = service(model, center, delay: .seconds(600))
            service.start()
            await service.finish()
            try await pause()
            #expect(center.plans.isEmpty)
            #expect(center.requests.keys.sorted() == ["home/t1"])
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

            let reads = center.reads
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
            #expect(center.reads > reads, "There is no new plan")
            #expect(unsaved.last == false, "The last plan is before the saves")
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

        private func changesOfSummerTime(in zone: TimeZone) throws -> [Date] {
            let first = try #require(zone.nextDaylightSavingTimeTransition(after: .now + 3 * 86_400))
            return [first, try #require(zone.nextDaylightSavingTimeTransition(after: first))]
        }

        @Test("T15-34 The next date of the macOS request is the date of the Reminder, also when summer time starts or ends",
              arguments: ["Asia/Dhaka", "Europe/Oslo", "America/New_York"], ["00:00", "01:30", "02:30", "03:00", "09:00", "23:59"])
        func requestHasTheDate(zone: String, time: String) throws {
            let zone = try #require(TimeZone(identifier: zone))
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let summer = try changesOfSummerTime(in: #require(TimeZone(identifier: "Europe/Oslo")))
            let winter = try changesOfSummerTime(in: #require(TimeZone(identifier: "America/New_York")))
            for change in summer + winter {
                for step in -1...1 {
                    let day = Day(try #require(calendar.date(byAdding: .day, value: step, to: change)), calendar: calendar)
                    var task = BoardTask(id: key.id, title: "Buy milk", status: "To Do")
                    task.due = Due(day: day, remind: try #require(ClockTime(time)))
                    let plan = ReminderPlan.reminders(
                        tasks: [key: task], projects: [BoardProject(id: "home", name: "Home")], now: .now, calendar: calendar
                    )
                    let reminder = try #require(plan.first)
                    let request = SystemReminderCenter.request(for: reminder, in: zone)
                    let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)
                    #expect(trigger.nextTriggerDate() == reminder.date, "\(day.text) \(time)")
                    #expect(!trigger.repeats)
                }
            }
        }

        @Test("T15-34 The macOS request has the title, the Project and the ID, and gives the same Reminder back")
        func requestHasTheTexts() throws {
            let reminder = Reminder(
                key: TaskKey(project: "client-work", id: "k7m2"), title: "Send the bill", project: "Client Work",
                date: try morning(of: "2099-01-01")
            )
            let request = SystemReminderCenter.request(for: reminder)
            #expect(request.identifier == "client-work/k7m2")
            #expect(request.content.title == "Send the bill")
            #expect(request.content.body == "Client Work")
            #expect(SystemReminderCenter.reminder(of: request) == reminder)
            let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)
            #expect(trigger.nextTriggerDate() == reminder.date)
        }

        @Test("T15-34 A request with an unknown ID or without a date gives no Reminder", arguments: ["old-id", "home/t1"])
        func requestOfAnotherVersion(id: String) {
            let content = UNMutableNotificationContent()
            content.title = "Buy milk"
            let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
            #expect(SystemReminderCenter.reminder(of: request) == nil)
        }

        @Test("T15-35 After a Reminder shows, a new plan follows and the next Reminder gets a place")
        func plansAgainAfterAReminder() async throws {
            _ = try #require(TestApplication.start())
            let model = model()
            let morning = try morning(of: "2099-01-01")
            model.tasks = [:]
            for number in 0..<65 {
                var task = BoardTask(id: "t\(number)", title: "Buy milk", status: "To Do")
                task.due = Due(day: try #require(Day(number == 0 ? "2099-01-01" : "2099-02-01")), remind: .morning)
                if number == 64 { task.due?.day = try #require(Day("2099-03-01")) }
                model.tasks[TaskKey(project: "home", id: task.id)] = task
            }
            let now = clock(from: morning - 3)
            let center = FakeCenter()
            var times: [Date] = []
            center.work = { times.append(now()) }
            center.showed = { $0.date <= now() }
            let service = service(model, center, now: now)
            service.start()
            try #require(await waits { center.last?.count == 64 })
            try #require(center.requests["home/t64"] == nil)
            #expect(await waits { center.requests["home/t64"] != nil }, "No new plan follows")
            #expect(try #require(times.last) >= morning)
        }

        @Test("T15-33 A Reminder whose time passed during a sleep of the Mac stays, and goes away when the Task is closed")
        func passedDuringASleep() async throws {
            _ = try #require(TestApplication.start())
            let model = model()
            try setDue("2099-01-01", in: model)
            var now = try morning(of: "2098-12-31")
            let center = FakeCenter()
            let service = service(model, center, delay: .seconds(600), now: { now })
            service.start()
            await service.finish()
            try #require(center.lastDays == ["2099-01-01"])
            now = try morning(of: "2099-01-01") + 1800
            await service.finish()
            #expect(center.lastDays == ["2099-01-01"])
            model.tasks[key]?.status = "Done"
            await service.finish()
            #expect(center.lastDays == [])
        }

        private func task(due: String) -> String { "---\ntitle: Buy milk\nstatus: To Do\ndue: \(due)\n---\n" }

        private func breakFile(_ name: String, in panel: Panel) async throws {
            let text = name == "project.md" ? "---\nname: Home\n---\n" : task(due: "2099-01-01")
            try panel.write(file: text.replacing("---\n", with: "---\n<<<<<<< HEAD\n", maxReplacements: 1), to: name)
            await panel.model.reload()
            try #require(panel.model.problems.count == 1)
            try #require(panel.model.loadError == nil)
        }

        @Test("T15-36 The Reminders of broken Tasks stay on each page, until the file is repaired or removed",
              arguments: ["t1.md", "project.md"], [false, true])
        func brokenFileKeepsTheReminders(file: String, isOnAllProjects: Bool) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            try panel.write(file: task(due: "2099-01-01"), to: "t1.md")
            try panel.write(file: task(due: "2099-02-01"), to: "t2.md")
            await panel.model.reload()
            panel.model.page = isOnAllProjects ? .all : .project("home")
            let center = FakeCenter()
            let service = service(panel.model, center, delay: .seconds(600))
            service.start()
            await service.finish()
            try #require(center.lastDays == ["2099-01-01", "2099-02-01"])

            try await breakFile(file, in: panel)
            await service.finish()
            #expect(center.lastDays == ["2099-01-01", "2099-02-01"], "The broken file removes a Reminder")

            if file == "project.md" { try panel.writeProject("home", name: "Home") }
            try panel.write(file: task(due: "2099-03-01"), to: "t1.md")
            await panel.model.reload()
            await service.finish()
            #expect(center.lastDays == ["2099-02-01", "2099-03-01"], "The repaired file has an old Reminder")

            try await breakFile(file, in: panel)
            await service.finish()
            #expect(center.lastDays == ["2099-02-01", "2099-03-01"])
            if file == "project.md" { try panel.removeProject() } else { try panel.remove(file) }
            await panel.model.reload()
            await service.finish()
            #expect(center.lastDays == (file == "project.md" ? [] : ["2099-02-01"]), "The removed file has an old Reminder")
        }

        @Test("T15-36 The pending Reminders stay when the file is already broken at the start of the app",
              arguments: ["t1.md", "project.md"])
        func brokenFileAtTheStart(file: String) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            try panel.write(file: task(due: "2099-01-01"), to: "t1.md")
            try await breakFile(file, in: panel)
            let model = BoardModel(disk: panel.model.disk, saveDelay: .seconds(60), changes: { _ in AsyncStream { _ in } })
            await model.start()
            let center = FakeCenter()
            center.requests = ["home/t1": try reminder(), "home/gone": try reminder("gone"), "work/t1": nil]
            let service = service(model, center, delay: .seconds(600))
            service.start()
            await service.finish()
            #expect(center.requests["home/t1"] == .some(try reminder()))
            #expect(center.requests["work/t1"] == nil)
            if file == "t1.md" { #expect(center.requests["home/gone"] == nil) }
        }

        @Test("T15-37 Text that the person types until the notification service answers is saved, without a message")
        func typingBeforeTheAnswer() async throws {
            _ = try #require(TestApplication.start())
            let delegate = AppDelegate()
            let center = FakeCenter()
            delegate.reminders = service(delegate.model, center, delay: .seconds(600))
            let panel = try await Panel(delegate: delegate)
            defer { panel.close() }
            delegate.reminders.start()
            center.work = {
                try? await Task.sleep(for: .milliseconds(200))
                delegate.model.setTitle("Typed title", for: key)
                delegate.model.setDescription("Typed text\n", for: key)
            }
            #expect(try await panel.quit(delegate), "The app does not close")
            #expect(panel.app.alerts == 0, "\(panel.app.alertTexts)")
            let saved = try await panel.fileTasks()[key]
            #expect(saved?.title == "Typed title")
            #expect(saved?.description == "Typed text\n")
        }

        @Test("T15-37 Text that the person types while the notification service never answers is saved, without a message")
        func typingWithoutAnAnswer() async throws {
            _ = try #require(TestApplication.start())
            let delegate = AppDelegate()
            let center = FakeCenter()
            defer { center.answerLate() }
            delegate.reminders = service(delegate.model, center, delay: .seconds(600))
            let panel = try await Panel(delegate: delegate)
            defer { panel.close() }
            delegate.reminders.start()
            center.silentCall = .pending
            panel.app.closeAnswers = []
            let typing = Task {
                guard await waits({ center.reads > 0 }) else { return 0 }
                var count = 0
                while panel.app.closeAnswers.isEmpty, panel.app.alerts == 0, count < 300 {
                    count += 1
                    delegate.model.setTitle("Title \(count)", for: key)
                    try? await Task.sleep(for: .milliseconds(100))
                }
                return count
            }
            #expect(try await panel.quit(delegate), "The app does not close")
            #expect(panel.app.alerts == 0, "\(panel.app.alertTexts)")
            let count = await typing.value
            #expect(count > 0)
            #expect(try await panel.fileTasks()[key]?.title == "Title \(count)")
        }

        @Test("T15-38 When the notification service does not answer one time, the later plans still work",
              arguments: FakeCenter.Call.allCases)
        private func plansAfterNoAnswer(call: FakeCenter.Call) async throws {
            _ = try #require(TestApplication.start())
            let model = model()
            try setDue("2099-01-01", in: model)
            let center = FakeCenter()
            defer { center.answerLate() }
            center.silentCall = call
            let service = service(model, center)
            service.start()
            try #require(await waits { center.reads > 0 })
            try await pause()
            center.silentCall = nil
            try setDue("2099-02-01", in: model)
            #expect(await waits { center.lastDays == ["2099-02-01"] }, "No later plan")
            model.tasks[key] = nil
            #expect(await waits { center.lastDays == [] }, "The old Reminder stays")
        }

        @Test("T15-38 A late answer of the notification service brings back no old Reminder")
        func lateAnswer() async throws {
            _ = try #require(TestApplication.start())
            let model = model()
            try setDue("2099-01-01", in: model)
            let center = FakeCenter()
            defer { center.answerLate() }
            center.silentCall = .pending
            let service = service(model, center)
            service.start()
            try #require(await waits { center.reads > 0 })
            center.silentCall = nil
            try setDue("2099-02-01", in: model)
            #expect(await waits { center.lastDays == ["2099-02-01"] }, "No later plan")
            model.tasks[key]?.status = "Done"
            #expect(await waits { center.lastDays == [] })
            center.answerLate()
            try await pause()
            #expect(center.lastDays == [])
        }

        @Test("T15-38 The app quits with a current plan, also when an earlier plan has no answer")
        func quitAfterNoAnswer() async throws {
            _ = try #require(TestApplication.start())
            let delegate = AppDelegate()
            let center = FakeCenter()
            defer { center.answerLate() }
            delegate.reminders = service(delegate.model, center)
            let panel = try await Panel(delegate: delegate)
            defer { panel.close() }
            center.requests = ["home/t1": try reminder()]
            center.silentCall = .pending
            delegate.reminders.start()
            try #require(await waits { center.reads > 0 })
            center.silentCall = nil
            delegate.model.setStatus("Done", for: key)
            #expect(try await panel.quit(delegate), "The app does not close")
            #expect(panel.app.alerts == 0)
            #expect(center.requests.isEmpty, "The old Reminder still shows")
        }

        @Test("T15-39 Clicks on Reminders of other Projects keep the typed text of a new Task and of a new Status", arguments: [
            ["work/x"], ["work/x", "shop/x"], ["work/x", "shop/x", "work/x"],
        ], [false, true])
        func clicksKeepTheTypedText(clicks: [String], isSlow: Bool) async throws {
            let panel = try await Panel(showsBoard: true)
            defer { panel.close() }
            for id in ["work", "shop"] {
                try panel.writeProject(id, name: id)
                try panel.write(file: task(due: "2099-01-01"), to: "../\(id)/x.md")
            }
            await panel.model.reload()
            panel.model.startQuickAdd(to: "To Do", in: "home")
            panel.model.quickAdd?.title = "Typed task"
            panel.state.newStatus = NewStatus(project: "home", name: "Typed status")
            await panel.settle()
            for id in clicks {
                panel.model.openReminder(id)
                if isSlow { await panel.settle() }
            }
            await panel.settle()
            #expect(panel.model.openTask.map { "\($0.project)/\($0.id)" } == clicks.last)
            #expect(panel.model.quickAdd?.title == "Typed task")
            #expect(panel.state.newStatus?.name == "Typed status")
            panel.model.page = .project("home")
            await panel.settle()
            #expect(panel.model.quickAdd?.title == "Typed task")
            #expect(panel.state.newStatus?.name == "Typed status")
        }

        @Test("T15-43 A Task that the person changes while the quit waits for the notification service is in the last plan",
              arguments: ["date", "close"], FakeCenter.Call.allCases)
        private func changeDuringTheQuit(change: String, call: FakeCenter.Call) async throws {
            _ = try #require(TestApplication.start())
            let delegate = AppDelegate()
            let center = FakeCenter()
            delegate.reminders = service(delegate.model, center, delay: .seconds(600))
            let panel = try await Panel(delegate: delegate)
            defer { panel.close() }
            for name in ["t1", "t2"] { try panel.write(file: task(due: "2099-01-01"), to: "\(name).md") }
            await delegate.model.reload()
            delegate.reminders.start()
            await delegate.reminders.finish()
            try #require(planned(center) == ["home/t1", "home/t2"])

            let newDay = try #require(Day("2099-02-01"))
            var isChanged = false
            let slowAnswer = {
                try? await Task.sleep(for: .milliseconds(100))
                guard !isChanged else { return }
                isChanged = true
                if change == "date" { delegate.model.setDue(newDay, for: key) } else { delegate.model.setStatus("Done", for: key) }
                try? await Task.sleep(for: .milliseconds(100))
            }
            if call == .pending { center.work = slowAnswer } else { center.changeWork = slowAnswer }
            delegate.model.setDue(Day("2099-03-01"), for: other)
            #expect(try await panel.quit(delegate), "The app does not close")
            #expect(panel.app.alerts == 0, "\(panel.app.alertTexts)")
            #expect(isChanged)
            #expect(center.lastDays == (change == "date" ? ["2099-02-01", "2099-03-01"] : ["2099-03-01"]))
            let saved = try await panel.fileTasks()[key]
            #expect(change == "date" ? saved?.due?.day == newDay : saved?.status == "Done")
        }

        @Test("T15-43 A Task that the person moves to the Trash while the quit waits for the notification service has no old Reminder")
        func trashDuringTheQuit() async throws {
            _ = try #require(TestApplication.start())
            let delegate = AppDelegate()
            let trash = ViewTrash()
            try trash.replaceSystemTrash(below: AppPaths.root)
            defer { ViewTrash.bringBackSystemTrash() }
            let center = FakeCenter()
            delegate.reminders = service(delegate.model, center, delay: .seconds(600))
            let panel = try await Panel(delegate: delegate)
            defer { panel.close() }
            for name in ["t1", "t2"] { try panel.write(file: task(due: "2099-01-01"), to: "\(name).md") }
            await delegate.model.reload()
            delegate.reminders.start()
            await delegate.reminders.finish()
            try #require(planned(center) == ["home/t1", "home/t2"])

            trash.hold()
            var isMoved = false
            center.work = {
                guard !isMoved else { return }
                isMoved = true
                Task { await delegate.model.trash(key) }
                Task {
                    try? await Task.sleep(for: .milliseconds(500))
                    trash.release()
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
            #expect(try await panel.quit(delegate), "The app does not close")
            #expect(panel.app.alerts == 0, "\(panel.app.alertTexts)")
            #expect(isMoved && delegate.model.tasks[key] == nil)
            #expect(planned(center) == ["home/t2"], "The old Reminder stays")
        }

        private func typeNewTask(in project: String, of panel: Panel) async {
            panel.model.startQuickAdd(to: "To Do", in: project)
            panel.model.quickAdd?.title = "Typed task"
            panel.state.newStatus = NewStatus(project: project, name: "Typed status")
            await panel.settle()
        }

        @Test("T15-45 After two clicks that come back at once, the new Task closes when the person leaves the page",
              arguments: ["home", "work"])
        func leavesThePageAfterTheClicks(project: String) async throws {
            let panel = try await Panel(showsBoard: true)
            defer { panel.close() }
            for id in ["work", "shop"] {
                try panel.writeProject(id, name: id)
                try panel.write(file: task(due: "2099-01-01"), to: "../\(id)/x.md")
            }
            await panel.model.reload()
            await typeNewTask(in: "home", of: panel)
            panel.model.openReminder("work/x")
            panel.model.openReminder("home/t1")
            await panel.settle()
            #expect(panel.model.page == .project("home"))
            #expect(panel.model.quickAdd?.title == "Typed task")
            #expect(panel.state.newStatus?.name == "Typed status")
            if project == "work" {
                panel.model.page = .project("work")
                await panel.settle()
                await typeNewTask(in: "work", of: panel)
                try #require(panel.model.quickAdd?.project == "work")
            }
            panel.model.page = .project("shop")
            await panel.settle()
            #expect(panel.model.quickAdd == nil)
            #expect(panel.state.newStatus == nil)
        }

        @Test("T15-47 After a late answer to a change, a new plan makes the pending Reminders correct again",
              arguments: ["date", "close"])
        func planAfterALateAnswer(change: String) async throws {
            _ = try #require(TestApplication.start())
            let model = model()
            try setDue("2099-01-01", in: model)
            let center = FakeCenter()
            defer { center.answerLate() }
            center.silentCall = .change
            var isAsked = false
            center.changeWork = { isAsked = true }
            let service = service(model, center)
            service.start()
            try #require(await waits { isAsked })
            try await pause()
            center.silentCall = nil
            var expected = ["2099-02-01", "2099-03-01"]
            var next = BoardTask(id: other.id, title: "Next", status: "To Do")
            next.due = Due(day: try #require(Day("2099-03-01")), remind: .morning)
            model.tasks[other] = next
            if change == "date" {
                try setDue("2099-02-01", in: model)
            } else {
                model.tasks[key]?.status = "Done"
                expected = ["2099-03-01"]
            }
            try #require(await waits { center.lastDays == expected })
            try await pause()

            let count = center.plans.count
            center.answerLate()
            try #require(await waits { center.plans.count > count })
            let old = try reminder()
            try #require(center.plans[count].contains { $0.date == old.date }, "The late answer does not bring the old Reminder")
            #expect(await waits { center.lastDays == expected }, "The old Reminder stays")
        }

        @Test("T15-47 A change without an answer is not done, so the end of the service makes the plan again")
        func changeWithoutAnAnswerIsNotDone() async throws {
            _ = try #require(TestApplication.start())
            let model = model()
            try setDue("2099-01-01", in: model)
            let center = FakeCenter()
            defer { center.answerLate() }
            let service = service(model, center, delay: .seconds(600))
            service.start()
            await service.finish()
            try #require(center.lastDays == ["2099-01-01"])
            var changes = 0
            center.changeWork = {
                changes += 1
                center.silentCall = changes == 1 ? .change : nil
            }
            model.tasks[key]?.status = "Done"
            await service.finish(within: .seconds(30))
            #expect(changes == 2)
            #expect(center.lastDays == [], "The old Reminder stays")
        }

        @Test("T15-48 A letter that is not finished while the quit waits for the notification service is saved",
              arguments: Field.allCases, [true, false])
        func letterDuringTheQuit(field: Field, serviceAnswers: Bool) async throws {
            _ = try #require(TestApplication.start())
            let delegate = AppDelegate()
            let center = FakeCenter()
            defer { center.answerLate() }
            delegate.reminders = service(delegate.model, center, delay: .seconds(600))
            let panel = try await Panel(delegate: delegate)
            defer { panel.close() }
            delegate.reminders.start()
            await delegate.reminders.finish()
            let editor = try await panel.editor(of: field)
            await panel.putCursor(after: field.word, in: editor)
            var hasLetter = false
            center.work = {
                try? await Task.sleep(for: .milliseconds(100))
                guard !hasLetter else { return }
                hasLetter = true
                editor.startLetter("কি")
                try? await Task.sleep(for: .milliseconds(100))
            }
            if !serviceAnswers { center.silentCall = .pending }
            delegate.model.setDue(Day("2099-01-01"), for: key)
            #expect(try await panel.quit(delegate), "The app does not close")
            #expect(panel.app.alerts == 0, "\(panel.app.alertTexts)")
            #expect(hasLetter)
            let saved = try #require(try await panel.fileTasks()[key])
            #expect(field.text(of: saved).contains(field.word + "কি"))
        }

        @Test("T15-49 When the person allows notifications in System Settings, a new plan follows without a change on the board")
        func planAfterThePermission() async throws {
            _ = try #require(TestApplication.start())
            let delegate = AppDelegate()
            let center = FakeCenter()
            center.state = .off
            delegate.reminders = service(delegate.model, center)
            let panel = try await Panel(delegate: delegate)
            defer { panel.close() }
            try panel.write(file: task(due: "2099-01-01"), to: "t1.md")
            await delegate.model.reload()
            delegate.reminders.start()
            try #require(await waits { delegate.reminders.isOff && center.lastDays == ["2099-01-01"] })
            try await pause()
            center.requests = [:]
            try await pause()
            try #require(center.requests.isEmpty)

            center.state = .on
            delegate.applicationDidBecomeActive(Notification(name: NSApplication.didBecomeActiveNotification))
            #expect(await waits { center.lastDays == ["2099-01-01"] }, "No new plan follows")
            #expect(!delegate.reminders.isOff)
            #expect(center.questions == 0)
        }

        @Test("T15-46 Without an answer and without a change, a new plan follows after each wait, and not sooner",
              arguments: FakeCenter.Call.allCases)
        private func planAfterASilentAnswer(call: FakeCenter.Call) async throws {
            _ = try #require(TestApplication.start())
            let model = model()
            try setDue("2099-01-01", in: model)
            let center = FakeCenter()
            defer { center.answerLate() }
            center.silentCall = call
            var times: [ContinuousClock.Instant] = []
            center.work = {
                times.append(.now)
                if times.count == 3 { center.silentCall = nil }
            }
            let service = ReminderService(model: model, isTest: false, delay: .milliseconds(200), retryDelay: 3, center: { center })
            service.start()
            #expect(await waits { center.lastDays == ["2099-01-01"] }, "No new plan follows")
            try await pause(.seconds(5))
            try #require(times.count == 3)
            #expect(zip(times, times.dropFirst()).allSatisfy { $1 - $0 >= .seconds(3) }, "A new plan comes too soon")
        }

        @Test("T15-46 The app waits 60 seconds before the new plan")
        func waitsForAMinute() throws {
            let service = ReminderService(model: model())
            let wait = try #require(Mirror(reflecting: service).children.first { $0.label == "retryDelay" })
            #expect(wait.value as? TimeInterval == 60)
        }
    }
}
