import SwiftUI

struct DraftField: View {
    let name: String
    let prompt: String
    @Binding var text: String
    let focusRequest: UUID
    let isFocused: FocusState<Bool>.Binding

    @State private var selection: TextSelection?
    @State private var placedRequest: UUID?

    var body: some View {
        TextField(name, text: $text, selection: $selection, prompt: Text(prompt).foregroundStyle(Color.muted))
            .textFieldStyle(.plain)
            .font(.ui(14))
            .foregroundStyle(Color.ink)
            .focused(isFocused)
            .accessibilityLabel(name)
            .onChange(of: focusRequest, initial: true) {
                placeCursor()
                isFocused.wrappedValue = true
            }
            .onChange(of: isFocused.wrappedValue) { placeCursor() }
    }

    private func placeCursor() {
        guard isFocused.wrappedValue, placedRequest != focusRequest else { return }
        placedRequest = focusRequest
        selection = TextSelection(insertionPoint: text.endIndex)
    }
}
