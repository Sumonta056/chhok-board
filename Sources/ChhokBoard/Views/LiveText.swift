import SwiftUI

struct LiveText<Content: View>: View {
    private let value: String
    private let isFocused: Bool
    private let send: (String, String) -> String?
    private let content: (Binding<String>) -> Content

    @State private var text: String
    @State private var accepted: String
    @State private var first: String

    init(
        value: String, isFocused: Bool, send: @escaping (_ text: String, _ first: String) -> String?,
        @ViewBuilder content: @escaping (Binding<String>) -> Content
    ) {
        self.value = value
        self.isFocused = isFocused
        self.send = send
        self.content = content
        _text = State(initialValue: value)
        _accepted = State(initialValue: value)
        _first = State(initialValue: value)
    }

    var body: some View {
        content(Binding { text } set: { type($0) })
            .onChange(of: value) {
                if value != accepted { showValue() }
            }
            .onChange(of: isFocused) {
                if !isFocused { showValue() }
            }
    }

    private func type(_ new: String) {
        guard new != text else { return }
        text = new
        accepted = send(new, first) ?? accepted
    }

    private func showValue() {
        accepted = value
        first = value
        text = value
    }
}
