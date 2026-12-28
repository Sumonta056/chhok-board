import ChhokBoardKit
import SwiftUI

struct DayPicker: View {
    let selection: Day?
    let busyDays: Set<Day>
    let select: (Day) -> Void

    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State private var cursor: Day
    @FocusState private var isFocused: Bool

    init(selection: Day?, busyDays: Set<Day>, select: @escaping (Day) -> Void) {
        self.selection = selection
        self.busyDays = busyDays
        self.select = select
        _cursor = State(initialValue: selection ?? AppPaths.today)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            VStack(spacing: 2) {
                PickerChoice("Today", detail: text(today)) { select(today) }
                PickerChoice("Tomorrow", detail: text(today.adding(days: 1))) { select(today.adding(days: 1)) }
                PickerChoice("In 1 week", detail: text(today.adding(days: 7))) { select(today.adding(days: 7)) }
            }
            Color.hairline.frame(height: 1)
            HStack(spacing: Space.xs) {
                Text(cursor.monthText(in: locale))
                    .text(14, line: 20, .semibold)
                    .foregroundStyle(Color.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, Space.sm)
                    .accessibilityAddTraits(.isHeader)
                MonthButton(isNext: false) { cursor = cursor.adding(months: -1) }
                MonthButton(isNext: true) { cursor = cursor.adding(months: 1) }
            }
            VStack(spacing: 2) {
                HStack(spacing: 2) {
                    ForEach(Array(WeekdayNames.short(in: locale).enumerated()), id: \.offset) { _, name in
                        Text(name)
                            .text(12, line: 16)
                            .foregroundStyle(Color.muted)
                            .frame(maxWidth: .infinity)
                    }
                }
                .accessibilityHidden(true)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
                    ForEach(days, id: \.self) { day in cell(day) }
                }
            }
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onKeyPress(keys: Set(Self.steps.keys), phases: [.down, .repeat]) { press in
                Self.steps[press.key].map { cursor = $0(cursor) }
                return .handled
            }
            .onKeyPress(keys: [.return, .space]) { _ in
                select(cursor)
                return .handled
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Days")
        }
        .frame(width: 252)
        .padding(Space.md)
        .presentationBackground(Color.card)
        .onExitCommand { dismiss() }
        .onAppear { isFocused = true }
    }

    private static let steps: [KeyEquivalent: (Day) -> Day] = [
        .leftArrow: { $0.adding(days: -1) }, .rightArrow: { $0.adding(days: 1) },
        .upArrow: { $0.adding(days: -7) }, .downArrow: { $0.adding(days: 7) },
        .pageUp: { $0.adding(months: -1) }, .pageDown: { $0.adding(months: 1) },
    ]

    private var today: Day { AppPaths.today }

    private var days: [Day] {
        MonthDays.days(around: cursor, firstWeekday: Calendar.current.firstWeekday)
    }

    private func text(_ day: Day) -> String { day.shortText(in: locale) }

    private func cell(_ day: Day) -> some View {
        let isBusy = busyDays.contains(day)
        return PickerCell(
            text: "\(day.day)", name: day.fullText(in: locale) + (isBusy ? ", has open tasks" : ""),
            isSelected: day == selection, isMarked: day == today, isFaint: !day.isInMonth(of: cursor), hasDot: isBusy
        ) { select(day) }
            .focusRing(radius: 4, isShown: isFocused && day == cursor)
            .zIndex(day == cursor ? 1 : 0)
    }
}

struct PickerChoice: View {
    private let name: String
    private let detail: String
    private let action: () -> Void

    @State private var isHovered = false

    init(_ name: String, detail: String, action: @escaping () -> Void) {
        self.name = name
        self.detail = detail
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.sm) {
                Text(name)
                    .text(14, line: 20)
                    .foregroundStyle(Color.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(detail)
                    .text(12, line: 16)
                    .monospacedDigit()
                    .foregroundStyle(Color.muted)
            }
            .padding(.horizontal, Space.sm)
            .frame(height: 32)
            .background(isHovered ? Color.field : .clear, in: .rect(cornerRadius: 8))
        }
        .buttonStyle(BareButtonStyle())
        .focusRing(radius: 4)
        .onHover { isHovered = $0 }
        .quickMotion(isHovered)
    }
}

struct PickerCell: View {
    let text: String
    let name: String
    let isSelected: Bool
    var isMarked = false
    var isFaint = false
    var hasDot = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(text)
                .text(13, line: 20, isSelected || isMarked ? .semibold : .medium)
                .monospacedDigit()
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(fill, in: .rect(cornerRadius: 8))
                .overlay(alignment: .bottom) {
                    if hasDot {
                        Circle()
                            .fill(isSelected ? Color.white : .muted)
                            .frame(width: 4, height: 4)
                            .padding(.bottom, 3)
                    }
                }
        }
        .buttonStyle(BareButtonStyle())
        .onHover { isHovered = $0 }
        .quickMotion(isHovered)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var ink: Color {
        if isSelected { return .white }
        if isMarked { return .accentInk }
        return isFaint ? .muted : .ink
    }

    private var fill: Color {
        if isSelected { return .accent }
        return isHovered ? .field : .clear
    }
}

struct MonthButton: View {
    let isNext: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isNext ? "chevron.right" : "chevron.left")
                .font(.system(size: 12, weight: .semibold))
        }
        .buttonStyle(FieldButtonStyle(isSquare: true))
        .focusRing(radius: 8)
        .help(isNext ? "Next month" : "Previous month")
        .accessibilityLabel(isNext ? "Next month" : "Previous month")
    }
}

enum WeekdayNames {
    static func short(in locale: Locale) -> [String] { ordered(calendar(locale).veryShortStandaloneWeekdaySymbols) }

    static func medium(in locale: Locale) -> [String] { ordered(calendar(locale).shortStandaloneWeekdaySymbols) }

    private static func calendar(_ locale: Locale) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        return calendar
    }

    private static func ordered(_ names: [String]) -> [String] {
        let first = Calendar.current.firstWeekday - 1
        return Array(names[first...] + names[..<first])
    }
}

extension Day {
    func monthText(in locale: Locale) -> String { start.formatted(style(locale).month(.wide).year()) }

    func shortText(in locale: Locale) -> String {
        start.formatted(style(locale).weekday(.abbreviated).day().month(.abbreviated))
    }

    func fullText(in locale: Locale) -> String {
        start.formatted(style(locale).weekday(.wide).day().month(.wide).year())
    }

    func weekdayText(in locale: Locale) -> String { start.formatted(style(locale).weekday(.wide)) }

    private func style(_ locale: Locale) -> Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: Calendar(identifier: .gregorian), timeZone: .gmt)
    }
}
