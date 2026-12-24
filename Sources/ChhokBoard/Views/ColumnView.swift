import ChhokBoardKit
import SwiftUI

struct ColumnView: View {
    let column: Column
    let project: BoardProject
    let focusedCard: FocusState<TaskKey?>.Binding
    let actions: CardActions

    @Environment(BoardModel.self) private var model
    @Environment(WindowState.self) private var window
    @State private var position = ScrollPosition()
    @State private var scroll = ScrollState()
    @State private var visible = Span(minY: 0, maxY: 0)
    @State private var frames: [String: Span] = [:]
    @State private var loaded: Set<String> = []
    @State private var corner = ColumnCorner()

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.bottom, Space.sm)
            VStack(spacing: 0) {
                if let draft {
                    QuickAddField(draft: draft)
                        .padding(.horizontal, Space.xs)
                        .padding(.top, Space.sm)
                }
                ScrollView { cards }
                    .scrollPosition($position)
                    .onScrollGeometryChange(for: ScrollState.self) {
                        ScrollState(offset: $0.contentOffset.y, end: max(0, $0.contentSize.height - $0.containerSize.height))
                    } action: { scroll = $1 }
                    .onGeometryChange(for: Span.self) { Span($0.frame(in: .named(Self.space))) } action: { visible = $0 }
            }
            .background(isTarget ? column.status.color.color.opacity(0.1) : .clear, in: .rect(cornerRadius: 12))
            .quickMotion(isTarget)
        }
        .task(id: scrollDirection) { await scrollCards(scrollDirection) }
        .onChange(of: draft == nil) { position.scrollTo(edge: .top) }
        .padding(Space.sm)
        .background(column.status.color.wash, in: .rect(cornerRadius: 12))
        .contentShape(.rect)
        .coordinateSpace(.named(Self.space))
        .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { corner.point = $0 }
        .onDrop(of: [.chhokTask], delegate: ColumnDrop(
            project: project.id, status: column.status.name, drag: window.drag, corner: corner
        ) { card, y in
            model.move(card, to: column.status.name, before: next(at: y, dragging: card))
        })
        .accessibilityElement(children: .contain)
        .accessibilityLabel(column.status.name)
    }

    private var cards: some View {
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
                CardView(
                    key: key, task: task, selected: model.openTask == key, focusedCard: focusedCard, actions: actions
                )
                    .overlay(alignment: .top) {
                        if isTarget, next == task.id {
                            LandingLine(color: column.status.color)
                                .padding(.horizontal, 1)
                                .offset(y: -6)
                        }
                    }
                    .zIndex(model.openTask == key ? 1 : 0)
                    .onGeometryChange(for: Span.self) { Span($0.frame(in: .named(Self.space))) } action: { frames[task.id] = $0 }
                    .task { actions.show(key) }
                    .onAppear { loaded.insert(task.id) }
                    .onDisappear { loaded.remove(task.id) }
            }
        }
        .overlay(alignment: .bottom) {
            if isTarget, next == nil {
                LandingLine(color: column.status.color)
                    .offset(y: column.tasks.isEmpty ? 3 : 11)
            }
        }
        .padding(.horizontal, Space.xs)
        .padding(.top, Space.sm)
        .padding(.bottom, Space.xxl)
    }

    nonisolated private static let space = "column"

    private var isTarget: Bool {
        window.drag.card?.project == project.id && window.drag.place?.status == column.status.name
    }

    private var next: String? {
        guard let card = window.drag.card, let place = window.drag.place else { return nil }
        return next(at: place.y, dragging: card)
    }

    private var scrollDirection: Double {
        guard isTarget, let place = window.drag.place else { return 0 }
        return BoardOrder.scrollDirection(at: place.y, top: visible.minY, bottom: visible.maxY)
    }

    private func next(at y: Double, dragging card: TaskKey) -> String? {
        let ids = column.tasks.map(\.id)
        let shown = ids.compactMap { id in loaded.contains(id) ? frames[id].map { (id, $0.minY, $0.maxY) } : nil }
        return BoardOrder.slot(at: y, frames: shown, dragging: card.id, in: ids)
    }

    private func scrollCards(_ direction: Double) async {
        while direction != 0, !Task.isCancelled {
            let target = min(max(scroll.offset + direction * 8, 0), scroll.end)
            if target != scroll.offset { position.scrollTo(y: target) }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    private var draft: QuickAdd? {
        guard let draft = model.quickAdd, draft.project == project.id, draft.status == column.status.name else { return nil }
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
                model.startQuickAdd(to: column.status.name, in: project.id)
            }
        }
        .padding(.leading, Space.sm)
        .frame(height: 32)
    }
}

nonisolated private struct ScrollState: Equatable {
    var offset = 0.0
    var end = 0.0
}

nonisolated private struct Span: Equatable {
    let minY: Double, maxY: Double

    init(minY: Double, maxY: Double) {
        self.minY = minY
        self.maxY = maxY
    }

    init(_ frame: CGRect) {
        self.init(minY: frame.minY, maxY: frame.maxY)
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
