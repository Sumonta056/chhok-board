import AppKit
import ChhokBoardKit
import SwiftUI

struct PropertyGrid: View {
    let key: TaskKey
    let task: BoardTask

    @Environment(BoardModel.self) private var model
    @Environment(ReminderService.self) private var reminders: ReminderService?

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: Space.md, verticalSpacing: Space.sm) {
            GridRow {
                FieldLabel("Status", width: 96)
                ChoiceMenu(
                    name: "Status", value: model.hasUnknownStatus(key) ? "Unknown status: \(task.status)" : task.status,
                    options: model.project(key.project)?.statuses.map(\.name) ?? [], selection: statusName,
                    ink: status?.color.ink ?? (model.hasUnknownStatus(key) ? .accentInk : .ink), fill: status?.color.tint ?? .field
                ) { $0 }
                    .locked(.status, of: key)
            }
            GridRow {
                FieldLabel("Priority", width: 96)
                ChoiceMenu(
                    name: "Priority", value: task.priority.rawValue.capitalized,
                    options: Priority.allCases, selection: priority
                ) { $0.rawValue.capitalized }
                    .locked(.priority, of: key)
            }
            GridRow {
                FieldLabel("Due date", width: 96)
                DueField(key: key, due: task.due)
                    .locked(.due, of: key)
            }
            if let due = task.due {
                GridRow {
                    FieldLabel("Reminder", width: 96)
                    VStack(alignment: .leading, spacing: Space.sm) {
                        ReminderField(key: key, due: due)
                            .locked(.due, of: key)
                        if reminders?.isOff == true { RemindersOffNote() }
                    }
                }
            }
            GridRow {
                FieldLabel("Tags", width: 96)
                TagsField(key: key, task: task)
                    .locked(.tags, of: key)
            }
        }
    }

    private var status: BoardStatus? {
        model.project(key.project)?.status(named: task.status)
    }

    private var statusName: Binding<String> {
        Binding { task.status } set: { model.setStatus($0, for: key) }
    }

    private var priority: Binding<Priority> {
        Binding { task.priority } set: { priority in model.edit(key) { $0.priority = priority } }
    }
}

struct ChoiceMenu<Option: Hashable>: View {
    let name: String
    let value: String
    let options: [Option]
    @Binding var selection: Option
    var ink = Color.ink
    var fill = Color.field
    let label: (Option) -> String

    var body: some View {
        Menu {
            Picker(name, selection: $selection) {
                ForEach(options, id: \.self) { Text(label($0)).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: Space.sm) {
                Text(value)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .accessibilityHidden(true)
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(PropertyButtonStyle(ink: ink, fill: fill))
        .focusRing(radius: 8)
        .accessibilityLabel(name)
        .accessibilityValue(value)
    }
}

struct PropertyButtonStyle: ButtonStyle {
    var ink = Color.ink
    var fill = Color.field

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .text(14, line: 20)
            .foregroundStyle(ink)
            .padding(.horizontal, Space.sm)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
    }
}

private struct DueField: View {
    let key: TaskKey
    let due: Due?

    @Environment(BoardModel.self) private var model
    @Environment(ReminderService.self) private var reminders: ReminderService?
    @Environment(\.locale) private var locale
    @Environment(\.isEnabled) private var isEnabled
    @State private var showsPicker = false

    var body: some View {
        HStack(spacing: Space.sm) { content }
            .popover(isPresented: $showsPicker, attachmentAnchor: .rect(.rect(CGRect(x: 8, y: 0, width: 268, height: 32))), arrowEdge: .bottom) {
                DayPicker(selection: due?.day, busyDays: model.busyDays(besides: key)) { day in
                    set(day)
                    showsPicker = false
                }
            }
            .onChange(of: isEnabled) { if !isEnabled { showsPicker = false } }
            .task { if Snapshot.opensPicker(of: .yearMonthDay) { showsPicker = true } }
    }

    private func set(_ day: Day) {
        model.setDue(day, for: key)
        Task { await reminders?.personSetDueDate() }
    }

    private func note(_ day: Day) -> String {
        if isLate { return "Late" }
        if day == AppPaths.today { return "Today" }
        return day == AppPaths.today.adding(days: 1) ? "Tomorrow" : day.weekdayText(in: locale)
    }

    private var isLate: Bool {
        model.tasks[key]?.isLate(today: AppPaths.today, closed: model.isClosed(key)) == true
    }

    @ViewBuilder private var content: some View {
        if let due {
            DateField(
                name: "Due date", elements: .yearMonthDay, symbol: "calendar", pickerName: "Choose a due date",
                note: note(due.day), noteInk: isLate ? .late : .muted, showsPicker: $showsPicker,
                date: Binding { due.day.start } set: { date in
                    guard model.tasks[key]?.due != nil else { return }
                    set(Day(date, calendar: .gmt))
                }
            )
            Button {
                model.setDue(nil, for: key)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(FieldButtonStyle(isSquare: true))
            .focusRing(radius: 8)
            .help("Remove the due date")
            .accessibilityLabel("Remove the due date")
        } else {
            Button {
                set(AppPaths.today)
                showsPicker = true
            } label: {
                HStack(spacing: Space.sm) {
                    CardSymbol("calendar")
                    Text("Add a due date")
                }
            }
            .buttonStyle(PropertyButtonStyle(ink: .muted))
            .focusRing(radius: 8)
        }
    }
}

private struct ReminderField: View {
    let key: TaskKey
    let due: Due

    @Environment(BoardModel.self) private var model
    @Environment(ReminderService.self) private var reminders: ReminderService?
    @Environment(\.isEnabled) private var isEnabled
    @State private var showsPicker = false

    var body: some View {
        DateField(
            name: "Reminder", elements: .hourMinute, symbol: "clock", pickerName: "Choose a reminder time",
            showsPicker: $showsPicker,
            date: Binding {
                due.day.start.addingTimeInterval(Double(due.remind.hour * 60 + due.remind.minute) * 60)
            } set: { date in
                let parts = Calendar.gmt.dateComponents([.hour, .minute], from: date)
                ClockTime(hour: parts.hour ?? 0, minute: parts.minute ?? 0).map(set)
            }
        )
        .popover(isPresented: $showsPicker, attachmentAnchor: .rect(.rect(CGRect(x: 8, y: 0, width: 268, height: 32))), arrowEdge: .bottom) { TimePicker(selection: due.remind, change: set) }
        .onChange(of: isEnabled) { if !isEnabled { showsPicker = false } }
        .task { if Snapshot.opensPicker(of: .hourMinute) { showsPicker = true } }
    }

    private func set(_ time: ClockTime) {
        guard model.tasks[key]?.due != nil else { return }
        model.setRemind(time, for: key)
        Task { await reminders?.personSetDueDate() }
    }
}

private struct RemindersOffNote: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("Reminders are off in System Settings")
                .text(13, line: 20)
                .foregroundStyle(Color.second)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open System Settings") { SystemReminderCenter.openSettings() }
                .buttonStyle(FieldButtonStyle())
                .focusRing(radius: 8)
        }
    }
}

private struct DateField: View {
    let name: String
    let elements: NSDatePicker.ElementFlags
    let symbol: String
    let pickerName: String
    var note = ""
    var noteInk = Color.muted
    @Binding var showsPicker: Bool
    @Binding var date: Date

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: Space.xs) {
            Button { showsPicker = true } label: {
                CardSymbol(symbol)
                    .foregroundStyle(Color.muted)
                    .padding(.leading, Space.sm)
                    .frame(height: 32)
            }
            .buttonStyle(BareButtonStyle())
            .focusRing(radius: 4)
            .help(pickerName)
            .accessibilityLabel(pickerName)
            PlainDatePicker(elements: elements, date: $date)
                .focused($isFocused)
                .accessibilityLabel(name)
                .fixedSize()
            Button { showsPicker = true } label: {
                Text(note)
                    .text(13, line: 20)
                    .foregroundStyle(noteInk)
                    .lineLimit(1)
                    .padding(.trailing, Space.sm)
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .trailing)
            }
            .buttonStyle(BareButtonStyle())
            .focusable(false)
            .accessibilityLabel(note)
            .accessibilityHidden(note.isEmpty)
        }
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .background(Color.field, in: .rect(cornerRadius: 8))
            .focusRing(radius: 8, isShown: isFocused)
    }
}

private struct PlainDatePicker: NSViewRepresentable {
    let elements: NSDatePicker.ElementFlags
    @Binding var date: Date

    func makeNSView(context: Context) -> NSDatePicker {
        let picker = NSDatePicker()
        picker.datePickerStyle = .textField
        picker.datePickerElements = elements
        picker.isBezeled = false
        picker.isBordered = false
        picker.focusRingType = .none
        picker.font = NSFont(name: "Avenir Next Medium", size: 14)
        picker.textColor = NSColor(Color.ink)
        picker.timeZone = .gmt
        picker.minDate = Day.first.start
        picker.maxDate = Day.last.start.addingTimeInterval(86_340)
        picker.target = context.coordinator
        picker.action = #selector(Coordinator.changeDate)
        return picker
    }

    func updateNSView(_ picker: NSDatePicker, context: Context) {
        context.coordinator.date = $date
        picker.locale = context.environment.locale
        picker.isEnabled = context.environment.isEnabled
        if picker.dateValue != date { picker.dateValue = date }
    }

    func makeCoordinator() -> Coordinator { Coordinator(date: $date) }

    final class Coordinator: NSObject {
        var date: Binding<Date>

        init(date: Binding<Date>) {
            self.date = date
        }

        @objc func changeDate(_ picker: NSDatePicker) {
            if date.wrappedValue != picker.dateValue { date.wrappedValue = picker.dateValue }
        }
    }
}

private struct TagsField: View {
    let key: TaskKey
    let task: BoardTask

    @Environment(BoardModel.self) private var model
    @State private var isFocused = false

    var body: some View {
        LiveTextField(name: "Tags", kind: .tags, value: text(task), isFocused: $isFocused) {
            model.tasks[key].map(text)
        } send: { text, _ in
            model.setTags(text, for: key)
        }
        .padding(.horizontal, Space.sm - 2)
        .padding(.vertical, 6)
        .background(Color.field, in: .rect(cornerRadius: 8))
        .focusRing(radius: 8, isShown: isFocused)
    }

    private func text(_ task: BoardTask) -> String { task.tags.joined(separator: ", ") }
}

private extension Calendar {
    static let gmt: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
}
