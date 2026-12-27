import AppKit
import ChhokBoardKit
import SwiftUI

struct DescriptionView: View {
    let key: TaskKey
    let task: BoardTask

    @Environment(BoardModel.self) private var model
    @State private var isWriting: Bool
    @State private var wantsFocus = false
    @State private var editor = KeptEditor()

    init(key: TaskKey, task: BoardTask) {
        self.key = key
        self.task = task
        _isWriting = State(initialValue: task.description.allSatisfy(\.isWhitespace))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                PanelHeading("Description")
                Spacer()
                HStack(spacing: 2) {
                    ModeButton(name: "Write", isOn: isWriting, action: write)
                    ModeButton(name: "Preview", isOn: !isWriting, action: preview)
                }
                .padding(2)
                .background(Color.field, in: .rect(cornerRadius: 8))
                .padding(.bottom, Space.sm)
            }
            if isWriting {
                MarkdownEditor(key: key, task: task, wantsFocus: $wantsFocus, kept: editor)
                    .locked(.description, of: key)
            } else {
                MarkdownPreview(task.description, attachments: model.attachments[key] ?? [], onToggle: toggle)
            }
        }
        .onDisappear { editor.view = nil }
    }

    private var toggle: ((Int, String, Bool) -> Void)? {
        guard !model.isLocked(.description, of: key) else { return nil }
        return { [model, key] line, text, done in model.toggleTaskItem(line: line, text: text, done: done, for: key) }
    }

    private func write() {
        guard !AttachmentPaste.hasSheet else { return }
        isWriting = true
        wantsFocus = !model.isLocked(.description, of: key)
    }

    private func preview() {
        guard !AttachmentPaste.hasSheet else { return }
        for window in NSApp.windows where window.firstResponder is MarkdownTextView { window.makeFirstResponder(nil) }
        isWriting = false
        wantsFocus = false
    }
}

private struct ModeButton: View {
    let name: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(name)
                .text(13, line: 20)
                .foregroundStyle(isOn ? Color.ink : .second)
                .padding(.horizontal, Space.md)
                .frame(height: 28)
                .background {
                    if isOn {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.card)
                            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.hairline).padding(-1) }
                    }
                }
        }
        .buttonStyle(BareButtonStyle())
        .focusRing(radius: 6)
        .keyboardShortcut(isOn ? nil : KeyboardShortcut("p", modifiers: [.command, .shift]))
        .help(isOn ? "" : "\(name) (⇧⌘P)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
