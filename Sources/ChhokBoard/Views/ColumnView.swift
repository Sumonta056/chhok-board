import ChhokBoardKit
import SwiftUI

struct ColumnView: View {
    let column: Column
    let project: BoardProject

    @Environment(BoardModel.self) private var model
    @Environment(WindowState.self) private var window
    @State private var position = ScrollPosition()

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.bottom, Space.sm)
            if let draft {
                QuickAddField(draft: draft)
                    .padding(.horizontal, Space.xs)
                    .padding(.top, Space.sm)
            }
            ScrollView {
                LazyVStack(spacing: Space.sm) {
                    if column.tasks.isEmpty, draft == nil {
                        Text("No tasks")
                            .text(13, line: 20)
                            .foregroundStyle(Color.muted)
                            .padding(.horizontal, Space.sm)
                            .padding(.vertical, Space.xxl)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(column.tasks) { task in
                        let key = TaskKey(project: project.id, id: task.id)
                        CardView(key: key, task: task, selected: model.openTask == key)
                            .zIndex(model.openTask == key ? 1 : 0)
                    }
                }
                .padding(.horizontal, Space.xs)
                .padding(.top, Space.sm)
                .padding(.bottom, Space.xxl)
            }
            .scrollPosition($position)
        }
        .onChange(of: draft == nil) { position.scrollTo(edge: .top) }
        .padding(Space.sm)
        .background(column.status.color.wash, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(column.status.name)
    }

    private var draft: QuickAdd? {
        guard let draft = window.quickAdd, draft.project == project.id, draft.status == column.status.name else { return nil }
        return draft
    }

    private var header: some View {
        HStack(spacing: Space.sm) {
            StatusGlyph(column.status, in: project)
            Text(column.status.name)
                .text(14, line: 20, .semibold)
                .foregroundStyle(column.status.color.ink)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Text(column.tasks.count, format: .number)
                .text(12, line: 16)
                .monospacedDigit()
                .foregroundStyle(Color.muted)
                .accessibilityLabel(column.tasks.count == 1 ? "1 task" : "\(column.tasks.count) tasks")
            Spacer(minLength: 0)
            AddTaskButton(status: column.status.name) {
                window.startQuickAdd(to: column.status.name, in: project.id)
            }
        }
        .padding(.leading, Space.sm)
        .frame(height: 32)
    }
}

private struct AddTaskButton: View {
    let status: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.second)
                .frame(width: 32, height: 32)
                .background(isHovered ? Color.raised : .clear, in: .rect(cornerRadius: 8))
        }
        .buttonStyle(BareButtonStyle())
        .focusRing(radius: 8)
        .onHover { isHovered = $0 }
        .quickMotion(isHovered)
        .help("Add a task to \(status)")
        .accessibilityLabel("Add a task to \(status)")
    }
}
