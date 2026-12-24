import ChhokBoardKit
import SwiftUI

struct BoardView: View {
    let project: BoardProject

    @Environment(BoardModel.self) private var model
    @Environment(WindowState.self) private var window
    @FocusState private var focusedCard: TaskKey?
    @State private var movedCard: TaskKey?
    @State private var moveCount = 0

    var body: some View {
        GeometryReader { area in
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: Space.lg) {
                        ForEach(model.columns(of: project.id)) { column in
                            ColumnView(
                                column: column, project: project, focusedCard: $focusedCard, movedCard: $movedCard,
                                moveCard: move
                            )
                            .frame(width: columnWidth(in: area.size.width))
                        }
                    }
                    .padding(.horizontal, Space.xxl)
                    .padding(.vertical, Space.xl)
                    .frame(height: area.size.height)
                }
                .onChange(of: model.quickAdd?.focusRequest) {
                    if let status = model.quickAdd?.status { reader.scrollTo(status) }
                }
                .task(id: moveCount) {
                    if moveCount > 0, let card = movedCard ?? focusedCard { reader.scrollTo(card.id) }
                }
            }
        }
        .dragContainer(for: DraggedCard.self, itemID: \.key) { (key: TaskKey) in
            window.drag.card = key
            return [DraggedCard(project: key.project, id: key.id)]
        }
        .dragConfiguration(DragConfiguration(
            operationsWithinApp: .init(allowCopy: false, allowMove: true),
            operationsOutsideApp: .init(allowCopy: false)
        ))
        .onDragSessionUpdated { session in
            if case .ended = session.phase { window.drag.end() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(project.name)
        .onDisappear {
            window.drag.end()
            if model.quickAdd?.project == project.id { model.closeQuickAdd() }
        }
    }

    private func move(_ key: TaskKey, _ direction: BoardModel.Direction) {
        let old = column(of: key)
        model.nudge(key, direction)
        guard let column = column(of: key) else { return }
        if column.id == old?.id { focusedCard = key } else { movedCard = key }
        moveCount += 1
        guard let index = column.tasks.firstIndex(where: { $0.id == key.id }) else { return }
        AccessibilityNotification.Announcement(
            "\(column.status.name), position \(index + 1) of \(column.tasks.count)"
        ).post()
    }

    private func column(of key: TaskKey) -> Column? {
        model.columns(of: key.project).first { $0.tasks.contains { $0.id == key.id } }
    }

    private func columnWidth(in width: Double) -> Double {
        let count = Double(project.statuses.count)
        let free = width - 2 * Space.xxl - (count - 1) * Space.lg
        return min(max(free / count, 248), 336)
    }
}
