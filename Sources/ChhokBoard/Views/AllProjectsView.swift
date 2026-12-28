import ChhokBoardKit
import SwiftUI

struct AllProjectsView: View {
    @Environment(BoardModel.self) private var model
    @State private var width = Double.infinity

    var body: some View {
        let sections = model.sections()
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                if sections.isEmpty {
                    Text("No open tasks match")
                        .text(13, line: 20)
                        .foregroundStyle(Color.muted)
                        .padding(.horizontal, Space.sm)
                        .padding(.vertical, Space.xxl)
                }
                ForEach(sections) { section in
                    ProjectTasks(section: section, isNarrow: isNarrow)
                }
            }
            .padding(.horizontal, isNarrow ? Space.sm : Space.xxl)
            .padding(.top, isNarrow ? Space.lg : Space.xxl)
            .padding(.bottom, 64)
            .frame(maxWidth: 1040, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("All Projects")
    }

    private var isNarrow: Bool { width < 600 }
}

private struct ProjectTasks: View {
    let section: ProjectSection
    let isNarrow: Bool

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Text(section.project.name)
                    .text(16, line: 20, .semibold)
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Text("\(section.tasks.count) open")
                    .text(12, line: 16)
                    .monospacedDigit()
                    .foregroundStyle(Color.muted)
                    .fixedSize()
            }
            .padding(.horizontal, Space.md)
            .padding(.bottom, Space.sm)
            ForEach(section.tasks) { task in
                TaskRow(task: task, project: section.project, isNarrow: isNarrow)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(section.project.name)
    }
}

private struct TaskRow: View {
    let task: BoardTask
    let project: BoardProject
    let isNarrow: Bool

    @Environment(BoardModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var isHovered = false

    var body: some View {
        Button {
            model.openTask = key
        } label: {
            HStack(spacing: Space.md) {
                priority.frame(width: isNarrow ? 72 : 88, alignment: .leading)
                TaskNumber(task: task).frame(width: 64, alignment: .leading)
                Text(task.title)
                    .text(14, line: 20, .semibold)
                    .foregroundStyle(Color.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !isNarrow { status.frame(width: 112, alignment: .leading) }
                due.frame(width: isNarrow ? nil : 112, alignment: .leading)
            }
            .foregroundStyle(Color.muted)
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .frame(minHeight: 40)
            .background(background)
            .overlay(alignment: .top) { Color.hairline.frame(height: 1) }
        }
        .buttonStyle(BareButtonStyle())
        .focusRing(radius: 4)
        .onHover { isHovered = $0 }
        .quickMotion(isHovered)
        .reportsFocus(of: key)
        .accessibilityLabel(task.title)
        .accessibilityValue(spokenDetails)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private var priority: some View {
        if task.priority == .none {
            Color.clear.frame(height: 0)
        } else {
            CardDetail(task.priority.rawValue.capitalized) { PriorityBars(priority: task.priority) }
        }
    }

    @ViewBuilder private var status: some View {
        if model.hasUnknownStatus(key) {
            CardDetail("Unknown status: \(task.status)") { CardSymbol("questionmark.circle") }
                .foregroundStyle(Color.accentInk)
        } else if let status = project.status(named: task.status) {
            CardDetail(status.name) { StatusGlyph(status, in: project) }
                .foregroundStyle(status.color.ink)
        }
    }

    @ViewBuilder private var due: some View {
        if let dueText {
            CardDetail(dueText) { CardSymbol("calendar") }
                .foregroundStyle(isLate ? Color.late : .muted)
        } else if !isNarrow {
            Color.clear.frame(height: 0)
        }
    }

    private var key: TaskKey { TaskKey(project: project.id, id: task.id) }
    private var isSelected: Bool { model.openTask == key }
    private var isLate: Bool { task.isLate(today: AppPaths.today, closed: false) }

    private var dueText: String? {
        task.due.map { DueText.text(for: $0.day, today: AppPaths.today, late: isLate, locale: locale) }
    }

    private var background: Color {
        if isSelected { return .raised }
        return isHovered ? .field : .clear
    }

    private var spokenDetails: String {
        var parts = [model.hasUnknownStatus(key) ? "Unknown status: \(task.status)" : "Status \(task.status)"]
        if task.priority != .none { parts.append("Priority \(task.priority.rawValue)") }
        if let dueText { parts.append("Due date \(dueText)") }
        return parts.joined(separator: ", ")
    }
}
