import Foundation

public enum DueText {
    public static func text(for day: Day, today: Day, late: Bool, locale: Locale) -> String {
        if late { return "Late, \(date(day, today: today, locale: locale))" }
        if day == today { return "Today" }
        if day == dayAfter(today) { return "Tomorrow" }
        return date(day, today: today, locale: locale)
    }

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func start(of day: Day) -> Date? {
        calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))
    }

    private static func dayAfter(_ day: Day) -> Day? {
        start(of: day)
            .flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }
            .map { Day($0, calendar: calendar) }
    }

    private static func date(_ day: Day, today: Day, locale: Locale) -> String {
        guard let date = start(of: day) else { return day.text }
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .day().month(.abbreviated)
        return date.formatted(day.year == today.year ? style : style.year())
    }
}
