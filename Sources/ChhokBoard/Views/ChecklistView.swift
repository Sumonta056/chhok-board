import AppKit
import ChhokBoardKit
import SwiftUI

@Observable
final class ChecklistState {
    private struct Newest {
        let draft: ChecklistDraft
        let texts: [UUID: String]

        init(_ draft: ChecklistDraft) {
            self.draft = draft
            texts = Dictionary(uniqueKeysWithValues: draft.rows.map { ($0.id, $0.text) })
        }
    }

    private(set) var draft: ChecklistDraft {
        didSet {
            shown = nil
            newest = nil
        }
    }
    var wantedFocus: UUID?
    @ObservationIgnored var middles: [UUID: Double] = [:]
    @ObservationIgnored var ignoresHeldDelete = false
    @ObservationIgnored private var dragged: (start: CGPoint, id: UUID, text: String)?
    @ObservationIgnored private var seen: [ChecklistItem]
    @ObservationIgnored private var shown: Newest?
    @ObservationIgnored private var newest: (items: [ChecklistItem], match: Newest)?
    @ObservationIgnored private let key: TaskKey

    init(_ items: [ChecklistItem], key: TaskKey) {
        draft = ChecklistDraft(items)
        seen = items
        self.key = key
    }

    func text(of id: UUID, in model: BoardModel) -> String? {
        let current = shown ?? Newest(draft)
        shown = current
        return newest(in: model)?.texts[id] ?? current.texts[id]
    }

    func showNewest(of model: BoardModel) {
        let hadRemovedItem = draft.hasRemovedItem
        take(model, keeping: LiveTextView.unfinishedItem)
        if !hadRemovedItem, draft.hasRemovedItem { LiveTextView.finishLetter() }
        dropRemovedItems()
    }

    func dropRemovedItems() {
        if draft.hasRemovedItem { draft.dropRemovedItems(except: LiveTextView.unfinishedItem) }
    }

    func drag(_ id: UUID, from start: CGPoint, to y: Double, in model: BoardModel) {
        if dragged?.start != start || dragged?.id != id { dragged = (start, id, text(of: id) ?? "") }
        change(id, seen: dragged?.text, in: model) { $0.drag(id, to: y, middles: middles) }
    }

    func endDrag() { dragged = nil }

    func change(_ id: UUID, seen text: String? = nil, in model: BoardModel, _ action: (inout ChecklistDraft) -> Void) {
        let text = text ?? self.text(of: id)
        change(in: model) { draft in
            if let text, !draft.hasDifferentItem(id, than: text) { action(&draft) }
        }
    }

    @discardableResult
    func change<Result>(
        in model: BoardModel, keeping id: UUID? = nil, _ action: (inout ChecklistDraft) -> Result
    ) -> Result {
        take(model, keeping: id ?? LiveTextView.unfinishedItem)
        var next = draft
        let result = action(&next)
        guard !model.isLocked(.checklist, of: key) else { return result }
        let isChanged = next.items != draft.items || next.rows.count < draft.rows.count
        if next != draft { draft = next }
        if isChanged {
            model.setChecklist(next.items, for: key)
            take(model, keeping: LiveTextView.unfinishedItem)
        }
        dropRemovedItems()
        return result
    }

    private func text(of id: UUID) -> String? {
        draft.rows.first { $0.id == id }?.text
    }

    private func newest(in model: BoardModel) -> Newest? {
        guard let items = model.tasks[key]?.checklist else { return nil }
        if let newest, newest.items == items { return newest.match }
        guard items != seen else {
            seen = items
            return nil
        }
        var next = draft
        next.update(from: items)
        let match = Newest(next)
        newest = (items, match)
        return match
    }

    private func take(_ model: BoardModel, keeping id: UUID?) {
        guard var next = newest(in: model)?.draft else { return }
        if let id { next.keep(id, of: draft) }
        if next != draft { draft = next }
        newest = nil
        if let items = model.tasks[key]?.checklist { seen = items }
    }
}

struct ChecklistView: View {
    private nonisolated static let space = "checklist"

    let key: TaskKey
    let items: [ChecklistItem]

    @Environment(BoardModel.self) private var model
    @State private var state: ChecklistState

    init(key: TaskKey, items: [ChecklistItem]) {
        self.key = key
        self.items = items
        _state = State(initialValue: ChecklistState(items, key: key))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelHeading("Checklist")
            ForEach(Array(state.draft.rows.enumerated()), id: \.element.id) { index, row in
                ChecklistRow(
                    row: row, index: index, space: Self.space, state: state, press: press
                )
                .onGeometryChange(for: Double.self) { $0.frame(in: .named(Self.space)).midY } action: { state.middles[row.id] = $0 }
            }
            Button("Add an item") { state.wantedFocus = state.change(in: model) { $0.add() } }
                .buttonStyle(PropertyButtonStyle(ink: .muted))
                .focusRing(radius: 8)
                .padding(.top, Space.xs)
        }
        .coordinateSpace(.named(Self.space))
        .onChange(of: items) { state.showNewest(of: model) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Checklist")
    }

    private func press(_ selector: Selector, in id: UUID) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline):
            state.wantedFocus = state.change(in: model) { $0.pressReturn(in: id) }
            return true
        case #selector(NSResponder.deleteBackward):
            let isHeld = NSApp.currentEvent.map { $0.type == .keyDown && $0.isARepeat } ?? false
            if !isHeld { state.ignoresHeldDelete = false }
            guard state.text(of: id, in: model)?.isEmpty == true else { return state.ignoresHeldDelete }
            guard !isHeld else { return true }
            state.wantedFocus = state.change(in: model) { $0.pressDelete(in: id) }
            state.ignoresHeldDelete = true
            return true
        default:
            return false
        }
    }
}

private struct ChecklistRow: View {
    let row: ChecklistDraft.Row
    let index: Int
    let space: String
    let state: ChecklistState
    let press: (Selector, UUID) -> Bool

    @Environment(BoardModel.self) private var model
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @State private var isFocused = false
    @State private var isHovered = false
    @GestureState private var isDragged = false

    var body: some View {
        HStack(alignment: .top, spacing: Space.sm) {
            Toggle(name, isOn: Binding { row.done } set: { done in change { $0.setDone(done, of: row.id) } })
                .toggleStyle(.checkbox)
                .labelsHidden()
                .tint(.accent)
                .frame(width: 16, height: 20)
            text
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: Space.xs) {
                grip
                RowIcon(name: "Remove \(name)", symbol: "xmark") { change { $0.remove(row.id) } }
            }
            .opacity(isHovered || isFocused || isDragged || isVoiceOverOn ? 1 : 0)
        }
        .padding(.vertical, Space.xs)
        .background {
            if isDragged { RoundedRectangle(cornerRadius: 8).fill(Color.raised).padding(.horizontal, -Space.xs) }
        }
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .quickMotion(isHovered)
    }

    private func change(_ action: (inout ChecklistDraft) -> Void) {
        state.change(row.id, in: model, action)
    }

    private func move(by step: Int) {
        change { draft in
            if let index = draft.rows.firstIndex(where: { $0.id == row.id }) { draft.move(row.id, to: index + step) }
        }
    }

    private var name: String { row.text.isEmpty ? "new item" : row.text }

    private var text: some View {
        LiveTextField(
            name: "Checklist item \(index + 1)", kind: .item, value: row.text, isFocused: $isFocused,
            newest: { state.text(of: row.id, in: model) },
            send: { text, _ in state.change(in: model, keeping: row.id) { $0.setText(text, of: row.id) } },
            isMuted: row.done, wantsFocus: state.wantedFocus == row.id,
            focusTaken: { state.wantedFocus = nil }, item: row.id, letterEnded: { state.dropRemovedItems() },
            handles: { press($0, row.id) }
        )
        .padding(.horizontal, -2)
        .focusRing(radius: 4, isShown: isFocused)
        .onChange(of: isFocused) {
            if !isFocused { state.change(in: model) { $0.finishText(of: row.id) } }
        }
    }

    private var grip: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color.muted)
            .frame(width: 20, height: 20)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .named(space))
                    .updating($isDragged) { _, isDragged, _ in isDragged = true }
                    .onChanged { state.drag(row.id, from: $0.startLocation, to: $0.location.y, in: model) }
                    .onEnded { _ in state.endDrag() }
            )
            .help("Drag to move this item")
            .accessibilityLabel("Move \(name)")
            .accessibilityAction(named: "Move up") { move(by: -1) }
            .accessibilityAction(named: "Move down") { move(by: 1) }
    }
}

private struct RowIcon: View {
    let name: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.muted)
                .frame(width: 20, height: 20)
        }
        .buttonStyle(BareButtonStyle())
        .focusRing(radius: 4)
        .help(name)
        .accessibilityLabel(name)
    }
}
