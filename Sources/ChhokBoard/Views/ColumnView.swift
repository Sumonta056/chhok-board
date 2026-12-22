import ChhokBoardKit
import SwiftUI

struct ColumnView: View {
    let column: Column
    let project: BoardProject

    @Environment(BoardModel.self) private var model

    var body: some View {
        VStack(spacing: Space.sm) {
            header
            ScrollView {
                LazyVStack(spacing: Space.sm) {
                    if column.tasks.isEmpty {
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
                    }
                }
                .padding(.horizontal, Space.xs)
                .padding(.top, Space.sm)
                .padding(.bottom, Space.xxl)
            }
        }
        .padding(Space.sm)
        .background(column.status.color.wash, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(column.status.name)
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
        }
        .padding(.leading, Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 32)
    }
}
