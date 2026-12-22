import ChhokBoardKit
import Foundation
import Testing

@Suite struct DueTextTests {
    private func text(_ day: String, today: String = "2026-12-22", late: Bool = false) throws -> String {
        DueText.text(
            for: try #require(Day(day)), today: try #require(Day(today)), late: late,
            locale: Locale(identifier: "en_GB")
        )
    }

    @Test("T01-40 The date text for today, tomorrow, this year, next year and late", arguments: [
        ("2026-12-22", false, "Today"),
        ("2026-12-23", false, "Tomorrow"),
        ("2026-12-25", false, "25 Dec"),
        ("2027-01-03", false, "3 Jan 2027"),
        ("2026-12-21", true, "Late, 21 Dec"),
    ])
    func dateText(_ day: String, _ late: Bool, _ expected: String) throws {
        #expect(try text(day, late: late) == expected)
    }

    @Test("T01-40 A late day in another year shows the year")
    func lateDayInAnotherYear() throws {
        #expect(try text("2025-12-31", late: true) == "Late, 31 Dec 2025")
    }

    @Test("T01-40 A past day of a closed Task is not late")
    func pastDayOfAClosedTask() throws {
        #expect(try text("2026-12-21") == "21 Dec")
        #expect(try text("2025-12-31") == "31 Dec 2025")
    }

    @Test("T01-40 Tomorrow can be in the next month or the next year", arguments: [
        ("2026-04-30", "2026-05-01"), ("2026-12-31", "2027-01-01"),
        ("2027-02-28", "2027-03-01"), ("2028-02-28", "2028-02-29"),
    ])
    func tomorrowAfterTheEndOfAMonth(_ today: String, _ tomorrow: String) throws {
        #expect(try text(tomorrow, today: today) == "Tomorrow")
    }
}
