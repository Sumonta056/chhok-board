import ChhokBoardKit
import SwiftUI

struct QuickAddField: View {
    let draft: QuickAdd

    @Environment(BoardModel.self) private var model
    @Environment(WindowState.self) private var window
    @FocusState private var isFocused: Bool
    @State private var selection: TextSelection?
    @State private var placedRequest: UUID?

    var body: some View {
        VStack(spacing: Space.sm) {
            TextField("Task title", text: title, selection: $selection, prompt: Text("Task title").foregroundStyle(Color.muted))
                .textFieldStyle(.plain)
                .font(.ui(14))
                .foregroundStyle(Color.ink)
                .focused($isFocused)
                .onSubmit { Task { await window.submitQuickAdd(to: model) } }
                .onExitCommand { window.closeQuickAdd() }
                .padding(.horizontal, Space.md + 1)
                .frame(height: 40)
                .background(Color.card, in: .rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentInk) }
            if let error = draft.error { ErrorNote(title: "The task was not created", message: error) }
        }
        .onChange(of: draft.focusRequest, initial: true) {
            placeCursor()
            isFocused = true
        }
        .onChange(of: isFocused) { placeCursor() }
    }

    private func placeCursor() {
        guard isFocused, placedRequest != draft.focusRequest else { return }
        placedRequest = draft.focusRequest
        selection = TextSelection(insertionPoint: draft.title.endIndex)
    }

    private var title: Binding<String> {
        Binding { window.quickAdd?.title ?? "" } set: { window.quickAdd?.title = $0 }
    }
}
