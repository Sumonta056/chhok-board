@testable import ChhokBoard
@testable import ChhokBoardKit
import Foundation
import Testing

private final class FakeCenter: ReminderCenter {
    var plans: [[Reminder]] = []
    var questions = 0

    func replaceAll(with reminders: [Reminder]) async { plans.append(reminders) }

    func askForPermission() async { questions += 1 }
}

extension ViewTests {
    @Suite(.serialized, .timeLimit(.minutes(2))) struct ReminderServiceTests {
        private func model() -> BoardModel {
            let root = FileManager.default.temporaryDirectory.appending(path: "ChhokBoardTests-\(UUID().uuidString)")
            let model = BoardModel(disk: BoardDisk(root: root), saveDelay: .seconds(60), changes: { _ in AsyncStream { _ in } })
            model.projects = [BoardProject(id: "home", name: "Home")]
            model.tasks = [key: BoardTask(id: key.id, title: "Buy milk", status: "To Do")]
            return model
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

        @Test("T15-09 In test mode the service never makes contact with the notification service")
        func testModeMakesNoContact() async throws {
            _ = try #require(TestApplication.start())
            try #require(AppPaths.isTest)
            let model = model()
            let center = FakeCenter()
            var contacts = 0
            let silent = ReminderService(model: model, delay: .zero, center: {
                contacts += 1
                return FakeCenter()
            })
            let active = ReminderService(model: model, isTest: false, delay: .zero, center: { center })
            silent.start()
            active.start()

            for day in ["2099-01-01", "2099-02-01"] {
                try setDue(day, in: model)
                await silent.personSetDueDate()
                await active.personSetDueDate()
                let isPlanned = await waits {
                    center.plans.last?.map(\.id) == ["home/t1"]
                        && center.plans.last?.first.map { Day($0.date, calendar: .current).text } == day
                }
                #expect(isPlanned, "The active service did not plan the Reminder")
            }
            #expect(center.questions > 0)
            #expect(contacts == 0)
        }

        @Test("T15-09 Outside test mode the service plans at the start, and does not ask for permission")
        func startDoesNotAsk() async throws {
            _ = try #require(TestApplication.start())
            let model = model()
            try setDue("2099-01-01", in: model)
            let center = FakeCenter()
            let service = ReminderService(model: model, isTest: false, delay: .zero, center: { center })
            service.start()
            #expect(await waits { center.plans.last?.map(\.id) == ["home/t1"] })
            model.tasks[key] = nil
            #expect(await waits { center.plans.last?.isEmpty == true })
            #expect(center.questions == 0)
        }
    }
}
