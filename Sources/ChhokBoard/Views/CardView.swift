import ChhokBoardKit
import SwiftUI

struct CardView: View {
    private let key: TaskKey
    private let task: BoardTask
    private let color: StatusColor
    private let selected: Bool
    private let focusedCard: FocusState<TaskKey?>.Binding
    private let actions: CardActions

    @Environment(BoardModel.self) private var model
    @Environment(WindowState.self) private var window
    @Environment(\.locale) private var locale
    @State private var isHovered = false
    @State private var showsFocus = false

    init(
        key: TaskKey, task: BoardTask, color: StatusColor, selected: Bool, focusedCard: FocusState<TaskKey?>.Binding,
        actions: CardActions
    ) {
        self.key = key
        self.task = task
        self.color = color
        self.selected = selected
        self.focusedCard = focusedCard
        self.actions = actions
    }

    var body: some View {
        Button(action: open) {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.md + 1)
                .background {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.card)
                        .shadow(color: .black.opacity(0.06), radius: 1, y: 1)
                }
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(border) }
                .overlay(alignment: .topTrailing) {
                    if selected { PointerStick().offset(x: 3, y: -7) }
                }
        }
        .buttonStyle(BareButtonStyle())
        .focusable(interactions: .edit)
        .focused(focusedCard, equals: key)
        .focusEffectDisabled()
        .focusRing(radius: 12, isShown: showsFocus)
        .onChange(of: focusedCard.wrappedValue == key, initial: true) { _, isFocused in
            showsFocus = isFocused && NSApp.currentEvent?.type != .leftMouseDown
        }
        .onKeyPress(keys: [.return, .space]) { _ in
            open()
            return .handled
        }
        .onKeyPress(keys: Set(Self.directions.keys), phases: [.down, .repeat], action: press)
        .draggable(containerItemID: key)
        .opacity(window.drag.card == key ? 0.4 : 1)
        .contextMenu { Button("Copy task number") { task.copyName(in: key.project) } }
        .onHover { isHovered = $0 }
        .quickMotion(isHovered)
        .accessibilityLabel(task.title)
        .accessibilityValue(spokenDetails)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction(named: "Move up") { actions.move(key, .up) }
        .accessibilityAction(named: "Move down") { actions.move(key, .down) }
        .accessibilityAction(named: "Move left") { actions.move(key, .left) }
        .accessibilityAction(named: "Move right") { actions.move(key, .right) }
    }

    private static let directions: [KeyEquivalent: BoardModel.Direction] = [
        .upArrow: .up, .downArrow: .down, .leftArrow: .left, .rightArrow: .right,
    ]

    private func open() {
        actions.open(key)
    }

    private func press(_ press: KeyPress) -> KeyPress.Result {
        guard press.modifiers.contains(.option), press.modifiers.isDisjoint(with: [.command, .control, .shift]),
              let direction = Self.directions[press.key] else { return .ignored }
        if focusedCard.wrappedValue == key { showsFocus = true }
        actions.press(key, direction)
        return .handled
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let image = attachments.first(where: \.isImage) {
                CardImage(url: image.url)
            }
            labels.padding(.bottom, Space.sm)
            Text(task.title)
                .text(14, line: 20, .semibold)
                .foregroundStyle(isClosed ? Color.second : .ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if hasDetails { details.padding(.top, Space.sm) }
            if model.hasUnknownStatus(key) {
                CardDetail("Unknown status: \(task.status)") { CardSymbol("questionmark.circle") }
                    .foregroundStyle(Color.accentInk)
                    .padding(.top, Space.sm)
            }
            if let versions {
                CardDetail(versions) { CardSymbol("doc.on.doc") }
                    .foregroundStyle(Color.accentInk)
                    .padding(.top, Space.sm)
            }
        }
    }

    private var versions: String? {
        model.conflicts[key].map { "Two versions of \($0.fieldNames)" }
    }

    private var labels: some View {
        HStack(spacing: Space.xs) {
            TaskLabel(back: color.tint, ink: color.ink) { TaskNumber(task: task) }
            if task.priority != .none {
                TaskLabel {
                    CardDetail(task.priority.rawValue.capitalized) { PriorityBars(priority: task.priority) }
                }
            }
        }
    }

    private var details: some View {
        FlowLayout {
            ForEach(Array(task.tags.enumerated()), id: \.offset) { _, tag in
                CardDetail(tag) {
                    Circle().fill(Color.tag(tag)).frame(width: 8, height: 8)
                }
                .foregroundStyle(Color.second)
            }
            if let dueText {
                CardDetail(dueText) { CardSymbol("calendar") }
                    .foregroundStyle(isLate ? Color.late : .muted)
            }
            if !task.checklist.isEmpty {
                CardDetail("\(doneCount)/\(task.checklist.count)") { CardSymbol("checkmark") }
            }
            if !attachments.isEmpty {
                CardDetail("\(attachments.count)") { CardSymbol("paperclip") }
            }
        }
        .foregroundStyle(Color.muted)
    }

    private var attachments: [Attachment] { model.attachments[key] ?? [] }
    private var isClosed: Bool { model.isClosed(key) }
    private var isLate: Bool { task.isLate(today: AppPaths.today, closed: isClosed) }
    private var doneCount: Int { task.checklist.count(where: \.done) }

    private var hasDetails: Bool {
        !task.tags.isEmpty || task.due != nil || !task.checklist.isEmpty || !attachments.isEmpty
    }

    private var dueText: String? {
        task.due.map { DueText.text(for: $0.day, today: AppPaths.today, late: isLate, locale: locale) }
    }

    private var border: Color {
        if selected { return .accentInk }
        return isHovered ? .muted : .hairline
    }

    private var spokenDetails: String {
        var parts = [model.hasUnknownStatus(key) ? "Unknown status: \(task.status)" : "Status \(task.status)"]
        if let number = task.number { parts.append("Task \(number)") }
        if task.priority != .none { parts.append("Priority \(task.priority.rawValue)") }
        if let dueText { parts.append("Due date \(dueText)") }
        if !task.checklist.isEmpty {
            parts.append("\(doneCount) of \(task.checklist.count) checklist items done")
        }
        if let versions { parts.append(versions) }
        return parts.joined(separator: ", ")
    }
}

struct CardDetail<Icon: View>: View {
    private let text: String
    private let icon: Icon

    init(_ text: String, @ViewBuilder icon: () -> Icon) {
        self.text = text
        self.icon = icon()
    }

    var body: some View {
        HStack(spacing: Space.xs) {
            icon
            Text(text)
                .text(12, line: 16)
                .monospacedDigit()
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct CardSymbol: View {
    private let name: String

    init(_ name: String) {
        self.name = name
    }

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 12, weight: .medium))
            .frame(width: 16, height: 16)
            .accessibilityHidden(true)
    }
}

struct PriorityBars: View {
    let priority: Priority

    var body: some View {
        ZStack {
            ForEach(0..<4) { bar in
                Path { path in
                    let x = 2.5 + Double(bar) * 3.6
                    path.move(to: CGPoint(x: x, y: 13))
                    path.addLine(to: CGPoint(x: x, y: 10.5 - Double(bar) * 2.5))
                }
                .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .opacity(bar < count ? 1 : 0.25)
            }
        }
        .frame(width: 16, height: 16)
    }

    private var count: Int {
        switch priority {
        case .urgent: 4
        case .high: 3
        case .normal: 2
        case .low: 1
        case .none: 0
        }
    }
}

private struct PointerStick: View {
    var body: some View {
        ZStack {
            line.stroke(Color.stickEdge, style: StrokeStyle(lineWidth: 10, lineCap: .round))
            line.stroke(Color.stick, style: StrokeStyle(lineWidth: 6, lineCap: .round))
        }
        .frame(width: 72, height: 72)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var line: Path {
        Path { path in
            path.move(to: CGPoint(x: 62, y: 8))
            path.addLine(to: CGPoint(x: 28, y: 62))
        }
    }
}
