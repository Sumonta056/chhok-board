import ChhokBoardKit
import SwiftUI

struct QuickAddField: View {
    let draft: QuickAdd
    var isSmall = false

    @Environment(BoardModel.self) private var model
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: Space.sm) {
            DraftField(
                name: "Task title", prompt: "Task title", text: title, focusRequest: draft.focusRequest, isFocused: $isFocused
            )
                .onSubmit { Task { await submit() } }
                .onExitCommand { model.closeQuickAdd() }
                .padding(.horizontal, isSmall ? 6 : Space.md + 1)
                .frame(height: isSmall ? 26 : 40)
                .background(Color.card, in: .rect(cornerRadius: isSmall ? 6 : 12))
                .overlay { RoundedRectangle(cornerRadius: isSmall ? 6 : 12).strokeBorder(Color.accentInk) }
            if !isSmall, let error = draft.error { ErrorNote(title: "The task was not created", message: error) }
        }
    }

    private func submit() async {
        await model.submitQuickAdd()
        guard let after = model.quickAdd, after.focusRequest != draft.focusRequest, let error = after.error else { return }
        AccessibilityNotification.Announcement(error).post()
    }

    private var title: Binding<String> {
        Binding { model.quickAdd?.title ?? "" } set: { model.quickAdd?.title = $0 }
    }
}
