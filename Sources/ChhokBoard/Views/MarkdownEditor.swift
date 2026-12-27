import ChhokBoardKit
import SwiftUI

final class KeptEditor {
    var view: MarkdownTextView? {
        didSet {
            oldValue?.isKept = false
            view?.isKept = true
        }
    }
}

struct MarkdownEditor: View {
    let key: TaskKey
    let task: BoardTask
    @Binding var wantsFocus: Bool
    let kept: KeptEditor

    @Environment(BoardModel.self) private var model
    @State private var isFocused = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            LiveTextField(
                name: "Description", kind: .editor, value: task.description, isFocused: $isFocused,
                newest: { [model, key] in model.tasks[key]?.description },
                send: { [model, key] text, _ in model.setDescription(text, for: key) },
                wantsFocus: wantsFocus, focusTaken: { [$wantsFocus] in $wantsFocus.wrappedValue = false }, kept: kept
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
