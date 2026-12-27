import ChhokBoardKit
import SwiftUI

struct MarkdownEditor: View {
    let key: TaskKey
    let task: BoardTask
    @Binding var wantsFocus: Bool

    @Environment(BoardModel.self) private var model
    @State private var isFocused = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            LiveTextField(
                name: "Description", kind: .editor, value: task.description, isFocused: $isFocused,
                newest: { model.tasks[key]?.description },
                send: { text, _ in model.setDescription(text, for: key) },
                wantsFocus: wantsFocus, focusTaken: { wantsFocus = false }
            )
            .padding(.vertical, Space.md)
            .padding(.horizontal, 7)
            .background(Color.field, in: .rect(cornerRadius: 8))
            .focusRing(radius: 8, isShown: isFocused)
            Text("Paste a screenshot to put it in the text")
                .text(12, line: 16)
                .foregroundStyle(Color.muted)
        }
    }
}
