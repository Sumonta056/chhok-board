import Foundation

public struct Day: Equatable, Comparable, Hashable, Sendable {
    public let year: Int, month: Int, day: Int

    public init?(_ text: String) {
        let parts = text.utf8.split(separator: UInt8(ascii: "-"), omittingEmptySubsequences: false)
        guard parts.count == 3,
              let year = number(parts[0], digits: 4...4),
              let month = number(parts[1], digits: 2...2), 1...12 ~= month,
              let day = number(parts[2], digits: 2...2), 1...Self.length(ofMonth: month, in: year) ~= day
        else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, calendar: Calendar) {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        year = gregorian.component(.year, from: date)
        month = gregorian.component(.month, from: date)
        day = gregorian.component(.day, from: date)
    }

    public var text: String { String(format: "%04d-%02d-%02d", year, month, day) }

    public static func < (first: Day, second: Day) -> Bool {
        (first.year, first.month, first.day) < (second.year, second.month, second.day)
    }

    static func length(ofMonth month: Int, in year: Int) -> Int {
        switch month {
        case 2: year.isMultiple(of: 4) && (!year.isMultiple(of: 100) || year.isMultiple(of: 400)) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }
}

public struct ClockTime: Equatable, Sendable {
    public let hour: Int, minute: Int

    public static let morning = ClockTime(hour: 9, minute: 0)!

    public init?(hour: Int, minute: Int) {
        guard 0..<24 ~= hour, 0..<60 ~= minute else { return nil }
        self.hour = hour
        self.minute = minute
    }

    public init?(_ text: String) {
        let parts = text.utf8.split(separator: UInt8(ascii: ":"), omittingEmptySubsequences: false)
        guard parts.count == 2,
              let hour = number(parts[0], digits: 1...2), hour < 24,
              let minute = number(parts[1], digits: 2...2), minute < 60
        else { return nil }
        self.init(hour: hour, minute: minute)
    }

    public var text: String { String(format: "%02d:%02d", hour, minute) }
}

public struct Due: Equatable, Sendable {
    public var day: Day
    public var remind: ClockTime

    public init(day: Day, remind: ClockTime) {
        self.day = day
        self.remind = remind
    }
}

private func number(_ text: Substring.UTF8View, digits: ClosedRange<Int>) -> Int? {
    let isNumber = text.allSatisfy { UInt8(ascii: "0")...UInt8(ascii: "9") ~= $0 }
    guard digits ~= text.count, isNumber else { return nil }
    return Int(Substring(text))
}
