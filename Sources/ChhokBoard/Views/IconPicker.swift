import ChhokBoardKit
import SwiftUI

struct IconPickerButton: View {
    let project: BoardProject
    @Binding var isOpen: Bool

    @State private var holdsFocus = false
    @FocusState private var isFocused: Bool

    var body: some View {
        TitleButton(name: "Change the icon", isFocused: isFocused) {
            isOpen = true
        } label: {
            ProjectIcon(project.icon)
        }
        .focusable(interactions: holdsFocus ? .automatic : .activate)
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.return, .space]) { _ in
            isOpen = true
            return .handled
        }
        .onChange(of: isOpen) { if !isOpen { holdsFocus = true } }
        .task(id: holdsFocus) { if holdsFocus { isFocused = true } }
        .onChange(of: isFocused) { if !isFocused { holdsFocus = false } }
        .popover(isPresented: $isOpen, arrowEdge: .bottom) { IconPicker(project: project) }
    }
}

struct TitleButton<Label: View>: View {
    let name: String
    var isFocused = false
    let action: () -> Void
    @ViewBuilder let label: Label

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            label
                .foregroundStyle(Color.second)
                .padding(Space.xs)
                .background(isHovered ? Color.raised : .clear, in: .rect(cornerRadius: 6))
        }
        .buttonStyle(BareButtonStyle())
        .padding(-Space.xs)
        .focusRing(radius: 2)
        .focusRing(radius: 2, isShown: isFocused)
        .onHover { isHovered = $0 }
        .quickMotion(isHovered)
        .help(name)
        .accessibilityLabel(name)
    }
}

private struct IconPicker: View {
    let project: BoardProject

    @Environment(BoardModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var cursor: Int
    @State private var error: String?
    @FocusState private var isFocused: Bool

    init(project: BoardProject) {
        self.project = project
        _cursor = State(initialValue: ProjectIcons.names.firstIndex(of: project.icon) ?? 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            IconGrid(selection: project.icon, cursor: isFocused ? ProjectIcons.names[cursor] : nil, select: select)
                .focusable()
                .focused($isFocused)
                .focusEffectDisabled()
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { move($0.key) }
                .onKeyPress(keys: [.return, .space]) { _ in
                    select(ProjectIcons.names[cursor])
                    return .handled
                }
            if let error {
                ErrorNote(title: "The icon was not changed", message: error)
                    .frame(width: IconGrid.width)
            }
        }
        .padding(Space.md)
        .presentationBackground(Color.card)
        .onExitCommand { dismiss() }
        .onAppear { isFocused = true }
    }

    private func move(_ key: KeyEquivalent) -> KeyPress.Result {
        let step = switch key {
        case .leftArrow: -1
        case .rightArrow: 1
        case .upArrow: -IconGrid.columns
        default: IconGrid.columns
        }
        if ProjectIcons.names.indices.contains(cursor + step) { cursor += step }
        return .handled
    }

    private func select(_ name: String) {
        Task {
            do {
                try await model.editProject(project.id) { $0.icon = name }
                dismiss()
            } catch {
                self.error = error.localizedDescription
                AccessibilityNotification.Announcement(error.localizedDescription).post()
            }
        }
    }
}

struct IconGrid: View {
    static let columns = 6
    static let width = 36.0 * 6 + Space.xs * 5

    let selection: String
    var cursor: String?
    let select: (String) -> Void

    var body: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.fixed(36), spacing: Space.xs), count: Self.columns),
            alignment: .leading, spacing: Space.xs
        ) {
            ForEach(ProjectIcons.names, id: \.self) { name in
                IconButton(name: name, isSelected: name == selection) { select(name) }
                    .focusRing(radius: 2, isShown: name == cursor)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Icon")
    }
}

private struct IconButton: View {
    let name: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            ProjectIcon(name)
                .foregroundStyle(isSelected ? Color.ink : .second)
                .frame(width: 36, height: 36)
                .background(background, in: .rect(cornerRadius: 6))
        }
        .buttonStyle(BareButtonStyle())
        .focusRing(radius: 6)
        .onHover { isHovered = $0 }
        .quickMotion(isHovered)
        .help(name.capitalized)
        .accessibilityLabel(name.capitalized)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var background: Color {
        if isSelected { return .raised }
        return isHovered ? .field : .clear
    }
}
