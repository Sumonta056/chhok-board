@testable import ChhokBoardKit
import Foundation
import Testing

@MainActor @Suite struct CalendarTests {
    private let board = TemporaryBoard()

    private func day(_ text: String) throws -> Day { try #require(Day(text)) }

    private func makeModel() async throws -> BoardModel {
        let model = BoardModel(disk: BoardDisk(root: board.root), saveDelay: .seconds(60), changes: { _ in AsyncStream { _ in } })
        await model.start()
        try #require(model.loadError == nil)
        return model
    }

    private func write(_ id: String, status: String = "To Do", due: String? = nil, order: Int = 1000, in project: String = "home") {
        let line = due.map { "due: \($0)\n" } ?? ""
        board.write("\(project)/\(id).md", "---\ntitle: Task \(id)\nstatus: \(status)\norder: \(order)\n\(line)---\n")
    }

    @Test("A number of days goes over the end of a month, a year and February", arguments: [
        ("2026-12-29", 7, "2027-01-05"),
        ("2027-01-01", -1, "2026-12-31"),
        ("2028-02-28", 1, "2028-02-29"),
        ("2027-02-28", 1, "2027-03-01"),
        ("2026-03-29", 1, "2026-03-30"),
        ("9999-12-31", 1, "9999-12-31"),
        ("0001-01-01", -1, "0001-01-01"),
    ])
    func addDays(_ start: String, _ count: Int, _ end: String) throws {
        #expect(try day(start).adding(days: count).text == end)
    }

    @Test("A number of months keeps the day, or takes the last day of a short month", arguments: [
        ("2026-12-15", 1, "2027-01-15"),
        ("2027-01-31", 1, "2027-02-28"),
        ("2028-03-31", -1, "2028-02-29"),
        ("2027-01-15", -1, "2026-12-15"),
        ("9999-12-15", 1, "9999-12-15"),
        ("0001-01-15", -1, "0001-01-15"),
    ])
    func addMonths(_ start: String, _ count: Int, _ end: String) throws {
        #expect(try day(start).adding(months: count).text == end)
    }

    @Test("A month starts on the first weekday of the person and has full weeks", arguments: [
        ("2026-12-22", 2, "2026-11-30", "2027-01-03"),
        ("2026-12-22", 1, "2026-11-29", "2027-01-02"),
        ("2027-02-10", 2, "2027-02-01", "2027-02-28"),
        ("2026-08-01", 2, "2026-07-27", "2026-09-06"),
    ])
    func weeks(_ any: String, _ firstWeekday: Int, _ first: String, _ last: String) throws {
        let days = MonthDays.days(around: try day(any), firstWeekday: firstWeekday)
        #expect(days.count.isMultiple(of: 7))
        #expect(days.first?.text == first)
        #expect(days.last?.text == last)
        #expect(zip(days, days.dropFirst()).allSatisfy { $0.adding(days: 1) == $1 })
    }

    @Test("The calendar puts each Task on its Due Date, and an open Task without one in its own row")
    func groups() async throws {
        board.write("home/project.md", "---\nname: Home\n---\n")
        board.write("work/project.md", "---\nname: Work\n---\n")
        write("a1", status: "In Progress", due: "2026-12-25")
        write("a2", due: "2026-12-25", order: 2000)
        write("a3", due: "2026-12-25")
        write("a4", status: "Done", due: "2026-12-26")
        write("b1")
        write("b2", status: "Done")
        write("c1", due: "2026-12-25", in: "work")
        let model = try await makeModel()
        let calendar = model.calendar(of: "home")
        #expect(calendar.days[try day("2026-12-25")]?.map(\.id) == ["a3", "a2", "a1"])
        #expect(calendar.days[try day("2026-12-26")]?.map(\.id) == ["a4"])
        #expect(calendar.days.count == 2)
        #expect(calendar.withoutDay.map(\.id) == ["b1"])

        model.filter.search = "a2"
        #expect(model.calendar(of: "home").days.values.flatMap { $0 }.map(\.id) == ["a2"])
        #expect(model.calendar(of: "home").withoutDay.isEmpty)
    }

    @Test("A dot shows the days of the other open Tasks, also with a filter")
    func busyDays() async throws {
        board.write("home/project.md", "---\nname: Home\n---\n")
        write("a1", due: "2026-12-25")
        write("a2", due: "2026-12-26")
        write("a3", status: "Done", due: "2026-12-27")
        let model = try await makeModel()
        model.filter.search = "nothing"
        #expect(model.busyDays(besides: TaskKey(project: "home", id: "a1")) == [try day("2026-12-26")])
    }

    @Test("A Task from a day of the calendar is saved with this Due Date")
    func addOnADay() async throws {
        board.write("home/project.md", "---\nname: Home\n---\n")
        let model = try await makeModel()
        model.page = .project("home")
        model.startQuickAdd(on: try day("2027-01-05"), in: "home")
        #expect(model.quickAdd?.status == "To Do")
        model.quickAdd?.title = "Buy milk"
        await model.submitQuickAdd()
        #expect(model.quickAdd == nil)
        let key = try #require(model.openTask)
        #expect(model.tasks[key]?.due == Due(day: try day("2027-01-05"), remind: .morning))
        #expect(!model.hasUnsavedEdits)
        #expect(board.read("home/\(key.id).md").contains("due: 2027-01-05"))
    }

    @Test("A move to a different day keeps the Reminder time and all other lines of the file")
    func moveToADay() async throws {
        board.write("home/project.md", "---\nname: Home\n---\n")
        board.write("home/a1.md", "---\ntitle: Task a1\nstatus: To Do\ndue: 2026-12-25\nremind: 17:30\nowner: me\n---\n\nText\n")
        let model = try await makeModel()
        let key = TaskKey(project: "home", id: "a1")
        model.setDue(try day("2026-12-29"), for: key)
        await model.flush()
        #expect(board.read("home/a1.md") == "---\ntitle: Task a1\nstatus: To Do\ndue: 2026-12-29\nremind: 17:30\nowner: me\n---\n\nText\n")
        model.setDue(nil, for: key)
        await model.flush()
        #expect(!board.read("home/a1.md").contains("due:"))
        #expect(board.read("home/a1.md").contains("owner: me"))
    }

    @Test("A clock time has only correct hours and minutes")
    func clockTime() {
        #expect(ClockTime(hour: 17, minute: 5)?.text == "17:05")
        #expect(ClockTime(hour: 24, minute: 0) == nil)
        #expect(ClockTime(hour: 0, minute: 60) == nil)
        #expect(ClockTime(hour: -1, minute: 0) == nil)
    }
}
