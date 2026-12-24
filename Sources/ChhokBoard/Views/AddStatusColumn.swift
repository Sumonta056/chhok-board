import ChhokBoardKit
import SwiftUI

struct AddStatusColumn: View {
    static let anchor = "add-status-column"

    let project: String
    @Binding var isOpen: Bool

    @Environment(BoardModel.self) private var model
    @State private var name = ""
    @State private var error: String?
    @State private var isSaving = false
    @State private var focusRequest = UUID()
    @FocusState private var isFocused: Bool

    static func width(isOpen: Bool) -> Double { isOpen ? 168 : 32 }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            if isOpen {
                field
                if let error { ErrorNote(title: "The status was not added", message: error) }
            } else {
                Button { isOpen = true } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(FieldButtonStyle(isSquare: true))
                .focusRing(radius: 8)
                .help("Add status")
                .accessibilityLabel("Add status")
            }
        }
        .frame(width: Self.width(isOpen: isOpen))
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.trailing, Space.xxl)
        .id(Self.anchor)
    }

    private var field: some View {
        DraftField(
            name: "Status name", prompt: "Status name", text: $name, focusRequest: focusRequest, isFocused: $isFocused
        )
        .onSubmit(add)
        .onExitCommand(perform: close)
        .padding(.horizontal, Space.md)
        .frame(height: 40)
        .background(Color.card, in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentInk) }
    }

    private func close() {
        guard !isSaving else { return }
        name = ""
        error = nil
        isOpen = false
    }

    private func add() {
        guard !isSaving, !name.singleLine.isEmpty else { return }
        isSaving = true
        let name = name
        Task {
            do {
                try await model.editProject(project) { try $0.addStatus(name) }
                isSaving = false
                close()
            } catch {
                isSaving = false
                self.error = error.localizedDescription
                focusRequest = UUID()
                AccessibilityNotification.Announcement(error.localizedDescription).post()
            }
        }
    }
}
