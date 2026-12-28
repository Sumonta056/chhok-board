import Foundation

public enum MonthDays {
    public static func days(around day: Day, firstWeekday: Int) -> [Day] {
        let first = day.firstOfMonth
        let skipped = (first.weekday - firstWeekday + 7) % 7
        let length = Day.length(ofMonth: day.month, in: day.year)
        let count = (skipped + length + 6) / 7 * 7
        let days = (0..<count).map { first.adding(days: $0 - skipped) }
        return Set(days).count == count ? days : days.reduce(into: []) { if $0.last != $1 { $0.append($1) } }
    }
}

extension Day {
    public static let first = Day("0001-01-01")!
    public static let last = Day("9999-12-31")!

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    public var start: Date {
        Self.calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
    }

    public var weekday: Int { Self.calendar.component(.weekday, from: start) }

    public var firstOfMonth: Day { Day(year: year, month: month, day: 1) }

    public func isInMonth(of other: Day) -> Bool { firstOfMonth == other.firstOfMonth }

    public func adding(days: Int) -> Day {
        guard let date = Self.calendar.date(byAdding: .day, value: days, to: start) else { return self }
        if date < Self.first.start { return .first }
        return date > Self.last.start ? .last : Day(date, calendar: Self.calendar)
    }

    public func adding(months: Int) -> Day {
        let count = year * 12 + month - 1 + months
        let (year, month) = (count / 12, count % 12 + 1)
        guard 1...9999 ~= year else { return self }
        return Day(year: year, month: month, day: min(day, Self.length(ofMonth: month, in: year)))
    }
}
