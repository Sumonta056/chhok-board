import AppKit
import ChhokBoardKit
import SwiftUI

@Observable
private final class ChecklistState {
    private(set) var draft: ChecklistDraft
    var wantedFocus: UUID?
    @ObservationIgnored var frames: [UUID: CGRect] = [:]

    init(_ items: [ChecklistItem]) {
        draft = ChecklistDraft(items)
    }

    func change<Result>(_ action: (inout ChecklistDraft) -> Result) -> Result {
        var next = draft
        let result = action(&next)
        if next != draft { draft = next }
        return result
    }

    func row(_ id: UUID) -> ChecklistDraft.Row? {
        draft.rows.first { $0.id == id }
    }

    func place(of id: UUID, at y: Double) -> Int {
        draft.rows.count { $0.id != id && (frames[$0.id]?.midY ?? .infinity) < y }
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
        _state = State(initialValue: ChecklistState(items))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelHeading("Checklist")
            ForEach(Array(state.draft.rows.enumerated()), id: \.element.id) { index, row in
                ChecklistRow(
                    row: row, index: index, count: state.draft.rows.count, space: Self.space, state: state,
                    change: change, press: press
                )
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { state.frames[row.id] = $0 }
            }
            Button("Add an item") { state.wantedFocus = state.change { $0.add() } }
                .buttonStyle(PropertyButtonStyle(ink: .muted))
                .focusRing(radius: 8)
                .padding(.top, Space.xs)
        }
        .coordinateSpace(.named(Self.space))
        .onChange(of: items) {
            guard let newest = model.tasks[key]?.checklist else { return }
            state.change { $0.update(from: newest) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Checklist")
    }

    private func change(_ action: (inout ChecklistDraft) -> Void) {
        let old = state.draft
        state.change(action)
        if state.draft != old { model.setChecklist(state.draft.items, for: key) }
    }

    private func press(_ selector: Selector, in id: UUID) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline):
            let next = state.change { $0.pressReturn(in: id) }
            if next != id { state.wantedFocus = next }
            return true
        case #selector(NSResponder.deleteBackward) where state.row(id)?.text.isEmpty == true:
            guard NSApp.currentEvent.map({ $0.type == .keyDown && $0.isARepeat }) != true else { return true }
            change { state.wantedFocus = $0.pressDelete(in: id) }
            return true
        default:
            return false
        }
    }
}

private struct ChecklistRow: View {
    let row: ChecklistDraft.Row
    let index: Int
    let count: Int
    let space: String
    let state: ChecklistState
    let change: ((inout ChecklistDraft) -> Void) -> Void
    let press: (Selector, UUID) -> Bool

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
                .accessibilityLabel(name)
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

    private var name: String { row.text.isEmpty ? "new item" : row.text }

    private var text: some View {
        LiveTextField(
            name: "Checklist item \(index + 1)", kind: .item, value: row.text, isFocused: $isFocused,
            newest: { state.row(row.id)?.text },
            send: { text, _ in change { $0.setText(text, of: row.id) } },
            isMuted: row.done, wantsFocus: state.wantedFocus == row.id, handles: { press($0, row.id) }
        )
        .padding(.horizontal, -2)
        .focusRing(radius: 4, isShown: isFocused)
        .onChange(of: isFocused) {
            if isFocused, state.wantedFocus == row.id { state.wantedFocus = nil }
            if !isFocused, let text = state.row(row.id)?.text { change { $0.setText(text.singleLine, of: row.id) } }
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
                    .onChanged { drag in change { $0.move(row.id, to: state.place(of: row.id, at: drag.location.y)) } }
            )
            .help("Drag to move this item")
            .accessibilityLabel("Move \(name)")
            .accessibilityAction(named: "Move up") { change { $0.move(row.id, to: index - 1) } }
            .accessibilityAction(named: "Move down") { change { $0.move(row.id, to: min(index + 1, count - 1)) } }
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
