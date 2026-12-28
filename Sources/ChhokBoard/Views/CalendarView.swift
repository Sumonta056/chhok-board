import ChhokBoardKit
import SwiftUI

struct CalendarView: View {
    let project: BoardProject

    @Environment(BoardModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var month = AppPaths.today.firstOfMonth

    var body: some View {
        let calendar = model.calendar(of: project.id)
        let days = MonthDays.days(around: month, firstWeekday: Calendar.current.firstWeekday)
        VStack(alignment: .leading, spacing: Space.md) {
            header
            if let error = draft?.error { ErrorNote(title: "The task was not created", message: error) }
            WithoutDayRow(tasks: calendar.withoutDay, project: project, draft: draft?.due == nil ? draft : nil)
            VStack(spacing: Space.xs) {
                HStack(spacing: 1) {
                    ForEach(Array(WeekdayNames.medium(in: locale).enumerated()), id: \.offset) { _, name in
                        Text(name)
                            .text(12, line: 16)
                            .foregroundStyle(Color.muted)
                            .padding(.leading, Space.sm)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .accessibilityHidden(true)
                grid(days, of: calendar)
            }
        }
        .padding(.horizontal, Space.xxl)
        .padding(.top, Space.lg)
        .padding(.bottom, Space.xxl)
        .dragsCards()
        .onChange(of: month) {
            if draft?.due != nil { model.closeQuickAdd() }
        }
        .onDisappear {
            if model.keepsTypedText(leaving: project.id) { return }
            if draft != nil { model.closeQuickAdd() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Calendar of \(project.name)")
    }

    private var draft: QuickAdd? { model.quickAdd.flatMap { $0.project == project.id ? $0 : nil } }

    private var header: some View {
        HStack(spacing: Space.sm) {
            Text(month.monthText(in: locale))
                .text(16, line: 20, .semibold)
                .foregroundStyle(Color.ink)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            Button("Today") { month = AppPaths.today.firstOfMonth }
                .buttonStyle(FieldButtonStyle())
                .focusRing(radius: 8)
            MonthButton(isNext: false) { month = month.adding(months: -1) }
            MonthButton(isNext: true) { month = month.adding(months: 1) }
        }
    }

    private func grid(_ days: [Day], of calendar: ProjectCalendar) -> some View {
        GeometryReader { area in
            let rows = days.count / 7
            let height = (area.size.height - Double(rows - 1)) / Double(rows)
            VStack(spacing: 1) {
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: 1) {
                        ForEach(days[row * 7..<row * 7 + 7], id: \.self) { day in
                            DayCell(
                                day: day, tasks: calendar.days[day] ?? [], project: project,
                                isInMonth: day.isInMonth(of: month), height: height,
                                draft: draft?.due == day ? draft : nil
                            )
                        }
                    }
                }
            }
        }
        .background(Color.hairline)
        .clipShape(.rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.hairline) }
    }
}

private struct DayCell: View {
    let day: Day
    let tasks: [BoardTask]
    let project: BoardProject
    let isInMonth: Bool
    let height: Double
    let draft: QuickAdd?

    @Environment(BoardModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var isHovered = false
    @State private var showsAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                Text("\(day.day)")
                    .text(12, line: 16, isToday ? .semibold : .medium)
                    .monospacedDigit()
                    .foregroundStyle(isToday ? Color.white : isInMonth ? .ink : .muted)
                    .frame(minWidth: 24, minHeight: 24)
                    .background(isToday ? Color.accent : .clear, in: .rect(cornerRadius: 6))
                    .accessibilityLabel(day.fullText(in: locale))
                Spacer(minLength: 0)
                AddOnDayButton(name: "Add a task on \(day.shortText(in: locale))", isShown: isHovered) {
                    model.startQuickAdd(on: day, in: project.id)
                }
            }
            if let draft { QuickAddField(draft: draft, isSmall: true) }
            ForEach(shownTasks) { TaskChip(key: TaskKey(project: project.id, id: $0.id), task: $0, project: project) }
            if shownTasks.count < tasks.count { more }
        }
        .padding(Space.xs)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frame(height: height)
        .background(isInMonth ? Color.card : .page)
        .clipped()
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .takesCards(.day(day), of: project.id)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(day.fullText(in: locale))
    }

    private var isToday: Bool { day == AppPaths.today }

    private var shownTasks: ArraySlice<BoardTask> {
        let space = height - 2 * Space.xs - 24 - (draft == nil ? 0 : 28)
        let all = Int(space / 26)
        return tasks.count <= all ? tasks[...] : tasks.prefix(max(0, Int((space - 22) / 26)))
    }

    private var more: some View {
        Button {
            showsAll = true
        } label: {
            Text(shownTasks.isEmpty ? "\(tasks.count) tasks" : "\(tasks.count - shownTasks.count) more")
                .text(12, line: 16)
                .foregroundStyle(Color.second)
                .lineLimit(1)
                .padding(.horizontal, 6)
                .frame(height: 20)
        }
        .buttonStyle(BareButtonStyle())
        .focusRing(radius: 2)
        .accessibilityLabel("Show all tasks of \(day.shortText(in: locale))")
        .popover(isPresented: $showsAll, arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(day.shortText(in: locale))
                    .text(13, line: 20, .semibold)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                ScrollView {
                    VStack(spacing: Space.xs) {
                        ForEach(tasks) { task in
                            TaskChip(
                                key: TaskKey(project: project.id, id: task.id), task: task, project: project, isDraggable: false
                            )
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(Double(tasks.count) * 28 - 4, 332))
            }
            .frame(width: 280)
            .padding(Space.md)
            .presentationBackground(Color.card)
            .onExitCommand { showsAll = false }
        }
    }
}

private struct WithoutDayRow: View {
    let tasks: [BoardTask]
    let project: BoardProject
    let draft: QuickAdd?

    var body: some View {
        HStack(spacing: Space.sm) {
            Text("No due date")
                .text(13, line: 20)
                .foregroundStyle(Color.second)
                .fixedSize()
            if let draft { QuickAddField(draft: draft, isSmall: true).frame(width: 200) }
            ScrollView(.horizontal) {
                HStack(spacing: Space.sm) {
                    ForEach(tasks) { task in
                        TaskChip(key: TaskKey(project: project.id, id: task.id), task: task, project: project)
                            .frame(maxWidth: 220)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .padding(.vertical, Space.sm)
            }
            .scrollIndicators(.never)
        }
        .padding(.horizontal, Space.md)
        .frame(height: 40)
        .background(Color.field)
        .takesCards(.withoutDay, of: project.id)
        .clipShape(.rect(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tasks without a due date")
    }
}

private struct TaskChip: View {
    let key: TaskKey
    let task: BoardTask
    let project: BoardProject
    var isDraggable = true

    @Environment(BoardModel.self) private var model
    @Environment(WindowState.self) private var window
    @State private var isHovered = false

    var body: some View {
        if isDraggable {
            chip
                .draggable(containerItemID: key)
                .opacity(window.drag.card == key ? 0.4 : 1)
        } else {
            chip
        }
    }

    private var chip: some View {
        let status = project.status(named: task.status) ?? project.statuses[0]
        let isLate = task.isLate(today: AppPaths.today, closed: status.closed)
        return Button { model.openTask = key } label: {
            HStack(spacing: Space.xs) {
                StatusGlyph(status, in: project)
                Text(task.title)
                    .text(12, line: 16)
                    .foregroundStyle(isLate ? Color.late : status.closed ? .muted : .ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Space.xs)
            .frame(height: 24)
            .background(status.color.tint, in: .rect(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(isSelected ? Color.accentInk : isHovered ? .muted : .clear, lineWidth: isSelected ? 2 : 1)
            }
        }
        .buttonStyle(BareButtonStyle())
        .focusRing(radius: 2)
        .onHover { isHovered = $0 }
        .quickMotion(isHovered)
        .help(task.title)
        .accessibilityLabel(task.title)
        .accessibilityValue("Status \(status.name)\(isLate ? ", late" : "")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var isSelected: Bool { model.openTask == key }
}

private struct AddOnDayButton: View {
    let name: String
    let isShown: Bool
    let action: () -> Void

    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isShown || isFocused ? Color.second : .clear)
                .frame(width: 24, height: 24)
                .background(isHovered ? Color.raised : .clear, in: .rect(cornerRadius: 6))
        }
        .buttonStyle(BareButtonStyle())
        .focused($isFocused)
        .focusEffectDisabled()
        .focusRing(radius: 2, isShown: isFocused)
        .onHover { isHovered = $0 }
        .help(name)
        .accessibilityLabel(name)
    }
}

private struct TakesCards: ViewModifier {
    let place: CardDrag.CalendarPlace
    let project: String

    @Environment(BoardModel.self) private var model
    @Environment(WindowState.self) private var window
    @Environment(ReminderService.self) private var reminders: ReminderService?
    @State private var corner = ColumnCorner()

    func body(content: Content) -> some View {
        content
            .overlay {
                if window.drag.calendarPlace == place {
                    Color.accentInk.opacity(0.12)
                        .overlay { Rectangle().strokeBorder(Color.accentInk, lineWidth: 2) }
                        .allowsHitTesting(false)
                }
            }
            .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { corner.point = $0 }
            .onDrop(of: [.chhokTask], delegate: CalendarDrop(
                place: place, drag: window.drag, corner: corner, canTake: canTake, move: move
            ))
    }

    private func canTake(_ card: TaskKey) -> Bool {
        guard card.project == project, !model.isLocked(.due, of: card) else { return false }
        return place != .withoutDay || !model.isClosed(card)
    }

    private func move(_ card: TaskKey) {
        guard case .day(let day) = place else { return model.setDue(nil, for: card) }
        guard model.tasks[card]?.due?.day != day else { return }
        model.setDue(day, for: card)
        Task { await reminders?.personSetDueDate() }
    }
}

private extension View {
    func takesCards(_ place: CardDrag.CalendarPlace, of project: String) -> some View {
        modifier(TakesCards(place: place, project: project))
    }
}
