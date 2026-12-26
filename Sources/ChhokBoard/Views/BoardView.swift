import ChhokBoardKit
import SwiftUI

struct CardActions {
    let open: (TaskKey) -> Void
    let show: (TaskKey) -> Void
    let move: (TaskKey, BoardModel.Direction) -> Void
    let press: (TaskKey, BoardModel.Direction) -> Void
}

private struct MovedCard {
    let key: TaskKey
    var isShown = false
}

struct BoardView: View {
    let project: BoardProject

    @Environment(BoardModel.self) private var model
    @Environment(WindowState.self) private var window
    @FocusState private var focusedCard: TaskKey?
    @State private var movedCard: MovedCard?
    @State private var moveCount = 0

    var body: some View {
        GeometryReader { area in
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: Space.lg) {
                        ForEach(model.columns(of: project.id)) { column in
                            ColumnView(
                                column: column, project: project, focusedCard: $focusedCard,
                                actions: CardActions(open: open, show: show, move: move, press: press)
                            )
                            .frame(width: columnWidth(in: area.size.width))
                        }
                        AddStatusColumn(project: project.id)
                    }
                    .padding(.leading, Space.xxl)
                    .padding(.vertical, Space.xl)
                    .frame(height: area.size.height)
                }
                .onChange(of: isAddingStatus) {
                    if isAddingStatus { reader.scrollTo(AddStatusColumn.anchor, anchor: .trailing) }
                }
                .onChange(of: model.quickAdd?.focusRequest) {
                    if let status = model.quickAdd?.status { reader.scrollTo(status) }
                }
                .task(id: moveCount) {
                    guard moveCount > 0 else { return }
                    if let card = movedCard?.key ?? focusedCard { reader.scrollTo(card.id) }
                    try? await Task.sleep(for: .seconds(1))
                    if !Task.isCancelled { movedCard = nil }
                }
            }
        }
        .onChange(of: focusedCard) { keepFocus() }
        .onChange(of: model.openTask) {
            if model.openTask != movedCard?.key { movedCard = nil }
        }
        .onChange(of: isMovedCardGone) {
            if isMovedCardGone { movedCard = nil }
        }
        .onChange(of: movedCard?.key ?? focusedCard, initial: true) { BoardFocus.shared.card = $1 }
        .onChange(of: isDraggedCardGone) {
            if isDraggedCardGone { window.drag.end() }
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
            if BoardFocus.shared.card?.project == project.id { BoardFocus.shared.card = nil }
            if model.keepsTypedText(leaving: project.id) { return }
            if model.quickAdd?.project == project.id { model.closeQuickAdd() }
            if isAddingStatus { window.newStatus = nil }
        }
    }

    private var isAddingStatus: Bool { window.newStatus?.project == project.id }

    private var isMovedCardGone: Bool {
        movedCard.map { column(of: $0.key) == nil } ?? false
    }

    private var isDraggedCardGone: Bool {
        window.drag.card.map { model.tasks[$0] == nil } ?? false
    }

    private func open(_ key: TaskKey) {
        if movedCard != nil { focusedCard = key }
        movedCard = nil
        model.openTask = key
    }

    private func show(_ key: TaskKey) {
        guard movedCard?.key == key else { return }
        movedCard?.isShown = true
        focusedCard = key
    }

    private func keepFocus() {
        guard let movedCard else { return }
        if focusedCard == movedCard.key {
            self.movedCard = nil
        } else if movedCard.isShown {
            focusedCard = movedCard.key
        }
    }

    private func press(_ key: TaskKey, _ direction: BoardModel.Direction) {
        if let movedCard {
            move(movedCard.key, direction)
        } else if focusedCard == key {
            move(key, direction)
        }
    }

    private func move(_ key: TaskKey, _ direction: BoardModel.Direction) {
        let old = column(of: key)
        model.nudge(key, direction)
        guard let column = column(of: key) else { return }
        if column.id != old?.id {
            movedCard = MovedCard(key: key)
        } else if movedCard == nil {
            focusedCard = key
        }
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
        let free = width - 2 * Space.xxl - count * Space.lg - AddStatusColumn.width(isOpen: isAddingStatus)
        return min(max(free / count, 248), 336)
    }
}
