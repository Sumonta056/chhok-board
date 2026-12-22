import ChhokBoardKit
import Foundation
import Testing

@Suite struct DueTests {
    private func calendar(_ zone: String) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        return calendar
    }

    private func task(due: String?) throws -> BoardTask {
        var task = BoardTask(id: "a1b2", title: "A", status: "To Do")
        if let due {
            task.due = Due(day: try #require(Day(due)), remind: .morning)
        }
        return task
    }

    @Test("T01-12 A correct date is read and written the same", arguments: [
        "2026-12-25", "2026-01-01", "2026-04-30", "2028-02-29", "2000-02-29",
    ])
    func readsCorrectDays(_ text: String) {
        #expect(Day(text)?.text == text)
    }

    @Test("T01-12 A date has its year, month and day")
    func readsThePartsOfADay() throws {
        let day = try #require(Day("2026-02-05"))
        #expect(day.year == 2026)
        #expect(day.month == 2)
        #expect(day.day == 5)
    }

    @Test("T01-12 A wrong date is refused", arguments: [
        "2026-02-30", "25/12/2026", "2026-02-29", "2100-02-29", "2026-04-31",
        "2026-13-01", "2026-00-10", "2026-12-00", "2026-12-32",
        "2026-12", "2026-12-25 10:00", "tomorrow", "",
    ])
    func refusesWrongDays(_ text: String) {
        #expect(Day(text) == nil)
    }

    @Test("T01-13 A correct time is written with two digits", arguments: [
        ("9:05", "09:05"), ("09:05", "09:05"), ("00:00", "00:00"), ("23:59", "23:59"),
    ])
    func readsCorrectTimes(_ text: String, _ expected: String) {
        #expect(ClockTime(text)?.text == expected)
    }

    @Test("T01-13 A wrong time is refused", arguments: [
        "24:00", "09:60", "25:10", "09", "09:00:00", "morning", "",
    ])
    func refusesWrongTimes(_ text: String) {
        #expect(ClockTime(text) == nil)
    }

    @Test("The default time is 09:00")
    func morningIsNine() {
        #expect(ClockTime.morning.hour == 9)
        #expect(ClockTime.morning.minute == 0)
        #expect(ClockTime.morning.text == "09:00")
        #expect(ClockTime("9:00") == .morning)
    }

    @Test("Days sort by year, then month, then day")
    func daysSortByTime() throws {
        let sorted = ["2025-12-31", "2026-01-31", "2026-02-01", "2026-02-02", "2027-01-01"]
        let days = try sorted.map { try #require(Day($0)) }
        #expect(days.reversed().sorted().map(\.text) == sorted)
    }

    @Test("A day from a date uses the time zone of the calendar", arguments: [
        ("2026-12-21T20:00:00Z", "UTC", "2026-12-21"),
        ("2026-12-21T20:00:00Z", "Asia/Dhaka", "2026-12-22"),
        ("2027-01-01T03:00:00Z", "America/New_York", "2026-12-31"),
    ])
    func dayFromADate(_ date: String, _ zone: String, _ expected: String) throws {
        let date = try Date(date, strategy: .iso8601)
        let day = Day(date, calendar: try calendar(zone))
        #expect(day.text == expected)
        #expect(day == Day(expected))
    }

    @Test("T01-39 Only an open task with an earlier due date is late", arguments: [
        ("2026-12-21", false, true),
        ("2025-12-31", false, true),
        ("2026-11-30", false, true),
        ("2026-12-22", false, false),
        ("2026-12-23", false, false),
        ("2027-01-01", false, false),
        ("2026-12-21", true, false),
        (nil, false, false),
        (nil, true, false),
    ] as [(String?, Bool, Bool)])
    func lateMeansAnEarlierDayAndOpen(_ due: String?, _ closed: Bool, _ late: Bool) throws {
        let today = try #require(Day("2026-12-22"))
        #expect(try task(due: due).isLate(today: today, closed: closed) == late)
    }

    @Test("T01-39 The time of the reminder does not make a task late")
    func reminderTimeIsNotLate() throws {
        let today = try #require(Day("2026-12-22"))
        var task = try task(due: "2026-12-22")
        task.due?.remind = try #require(ClockTime("00:00"))
        #expect(!task.isLate(today: today, closed: false))
    }

    @Test("T01-21 2,000 new IDs are short and unique")
    func newIDsAreShortAndUnique() {
        var used: Set<String> = []
        for _ in 0..<2000 { used.insert(BoardTask.newID(avoiding: used)) }
        #expect(used.count == 2000)
        #expect(used.allSatisfy { $0.wholeMatch(of: /[a-z][0-9][a-z][0-9]/) != nil })
    }

    @Test("T01-21 A new ID is longer when all short IDs are used", .timeLimit(.minutes(1)))
    func newIDIsLongerAfterManyCollisions() {
        let letters = "abcdefghijklmnopqrstuvwxyz".map(String.init)
        let pairs = letters.flatMap { letter in (0...9).map { "\(letter)\($0)" } }
        var used = Set(pairs.flatMap { first in pairs.map { first + $0 } })
        #expect(used.count == 67_600)
        for _ in 0..<20 {
            let id = BoardTask.newID(avoiding: used)
            #expect(id.wholeMatch(of: /[a-z][0-9][a-z][0-9][a-z][0-9]/) != nil)
            #expect(used.insert(id).inserted)
        }
    }

    @Test("Priorities sort with urgent first and none last")
    func urgentSortsFirst() {
        let order: [Priority] = [.urgent, .high, .normal, .low, .none]
        #expect(order.reversed().sorted() == order)
        #expect(Priority.allCases == order)
        #expect(Priority.urgent < Priority.high)
        #expect(!(Priority.low < Priority.low))
        #expect(order.map(\.rawValue) == ["urgent", "high", "normal", "low", "none"])
    }

    @Test("A new task has only its ID, title and status")
    func newTaskHasDefaults() {
        let task = BoardTask(id: "k7m2", title: "A", status: "Ideas")
        #expect(task.id == "k7m2")
        #expect(task.title == "A")
        #expect(task.status == "Ideas")
        #expect(task.priority == Priority.none)
        #expect(task.tags == [])
        #expect(task.due == nil)
        #expect(task.order == nil)
        #expect(task.checklist == [])
        #expect(task.description == "")
    }

    @Test("Tasks are different when one checklist item is different")
    func checklistCountsForEquality() {
        var first = BoardTask(id: "k7m2", title: "A", status: "To Do")
        first.checklist = [ChecklistItem(text: "One", done: false)]
        var second = first
        #expect(first == second)
        second.checklist[0].done = true
        #expect(first != second)
    }

    @Test("T01-56 A date with a sign, an extra dash, other digits or one digit is refused", arguments: [
        "+026-12-25", "2026-+1-25", "2026-12-25-", "-2026-12-25", "2026--12-25",
        "২০২৬-১২-২৫", "2026-2-5",
    ])
    func refusesUnusualDays(_ text: String) {
        #expect(Day(text) == nil)
    }

    @Test("T01-57 A time with a sign, an extra colon, other digits or a wrong number of digits is refused", arguments: [
        "+9:05", "-0:30", "09:+5", "09:05:", ":09:05", "০৯:০৫", "9:5", "009:05",
    ])
    func refusesUnusualTimes(_ text: String) {
        #expect(ClockTime(text) == nil)
    }

    @Test("T01-58 A day from a date is Gregorian for each calendar of the Mac", arguments: [
        Calendar.Identifier.buddhist, .japanese, .islamicUmmAlQura,
    ])
    func dayIsAlwaysGregorian(_ identifier: Calendar.Identifier) throws {
        var calendar = Calendar(identifier: identifier)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Dhaka"))
        let date = try Date("2026-12-21T20:00:00Z", strategy: .iso8601)
        #expect(Day(date, calendar: calendar).text == "2026-12-22")
    }

    @Test("T01-59 A new ID is not equal to a used ID with capital letters", .timeLimit(.minutes(1)))
    func newIDIgnoresCase() {
        let letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)
        let pairs = letters.flatMap { letter in (0...9).map { "\(letter)\($0)" } }
        let used = Set(pairs.flatMap { first in pairs.map { first + $0 } })
        #expect(used.count == 67_600)
        let id = BoardTask.newID(avoiding: used)
        #expect(id.wholeMatch(of: /[a-z][0-9][a-z][0-9][a-z][0-9]/) != nil)
    }
}
