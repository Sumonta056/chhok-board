import AppKit
import ChhokBoardKit
import SwiftUI

struct TaskPanel: View {
    let key: TaskKey
    let task: BoardTask

    @Environment(BoardModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                top
                    .padding(.trailing, -Space.sm)
                    .padding(.bottom, Space.md)
                TitleField(key: key, task: task)
                PropertyGrid(key: key, task: task)
                    .padding(.top, Space.xl)
                    .padding(.bottom, Space.xxl)
                Text("Description")
                    .text(13, line: 20, .semibold)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, Space.sm)
                DescriptionField(key: key, task: task)
            }
            .padding(.horizontal, Space.xxl)
            .padding(.top, Space.md)
            .padding(.bottom, 40)
        }
        .background(Color.card)
        .overlay(alignment: .leading) { Color.hairline.frame(width: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Task")
    }

    private var top: some View {
        HStack(spacing: Space.xs) {
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([AppPaths.root.appending(path: path)])
            } label: {
                Text(path)
                    .font(.code(12))
                    .foregroundStyle(Color.muted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .buttonStyle(BareButtonStyle())
            .focusRing(radius: 4)
            .help("Show \(path) in Finder")
            .accessibilityLabel("Show the file in Finder")
            .accessibilityValue(path)
            .frame(maxWidth: .infinity, alignment: .leading)
            PanelButton(name: "Move to Trash", symbol: "trash") {}
                .disabled(true)
            PanelButton(name: "Close the task", symbol: "xmark") { model.openTask = nil }
        }
        .frame(height: 40)
    }

    private var path: String { "\(key.project)/\(key.id).md" }
}

private struct PanelButton: View {
    let name: String
    let symbol: String
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.ink)
                .frame(width: 32, height: 32)
                .background(isHovered && isEnabled ? Color.raised : .clear, in: .rect(cornerRadius: 8))
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(BareButtonStyle())
        .focusRing(radius: 8)
        .onHover { isHovered = $0 }
        .quickMotion(isHovered)
        .help(name)
        .accessibilityLabel(name)
    }
}

private struct TitleField: View {
    let key: TaskKey
    let task: BoardTask

    @Environment(BoardModel.self) private var model
    @FocusState private var isFocused: Bool

    var body: some View {
        LiveText(value: task.title, isFocused: isFocused) { text in
            model.setTitle(text, for: key)
            return model.tasks[key]?.title
        } content: { text in
            TextField("Title", text: text, axis: .vertical)
                .textFieldStyle(.plain)
                .text(20, line: 28, .semibold)
                .foregroundStyle(Color.ink)
                .focused($isFocused)
                .onSubmit { isFocused = false }
                .focusRing(radius: 4, isShown: isFocused)
                .accessibilityLabel("Title")
        }
    }
}

private struct DescriptionField: View {
    let key: TaskKey
    let task: BoardTask

    @Environment(BoardModel.self) private var model
    @FocusState private var isFocused: Bool

    var body: some View {
        LiveText(value: task.description, isFocused: isFocused) { text in
            let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            model.edit(key) { $0.description = lines.joined(separator: "\n") }
            return model.tasks[key]?.description
        } content: { text in
            TextEditor(text: text)
                .textEditorStyle(.plain)
                .text(14, line: 22)
                .foregroundStyle(Color.ink)
                .scrollDisabled(true)
                .focused($isFocused)
                .onKeyPress(keys: [.tab, KeyEquivalent("\u{19}")]) { press in
                    if press.modifiers.contains(.shift) {
                        NSApp.keyWindow?.selectPreviousKeyView(nil)
                    } else {
                        NSApp.keyWindow?.selectNextKeyView(nil)
                    }
                    return .handled
                }
                .accessibilityLabel("Description")
                .padding(.vertical, Space.md)
                .padding(.horizontal, 7)
                .frame(minHeight: 240, alignment: .top)
                .background(Color.field, in: .rect(cornerRadius: 8))
                .focusRing(radius: 8, isShown: isFocused)
        }
    }
}
