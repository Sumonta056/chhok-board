import ChhokBoardKit
import SwiftUI

struct NewStatus {
    let project: String
    var name = ""
    var error: String?
}

struct AddStatusColumn: View {
    static let anchor = "add-status-column"

    let project: String

    @Environment(WindowState.self) private var window

    static func width(isOpen: Bool) -> Double { isOpen ? 168 : 32 }

    var body: some View {
        let isOpen = window.newStatus?.project == project
        Group {
            if isOpen {
                NewStatusField(project: project)
            } else {
                Button { window.newStatus = NewStatus(project: project) } label: {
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
}

private struct NewStatusField: View {
    let project: String

    @Environment(BoardModel.self) private var model
    @Environment(WindowState.self) private var window
    @State private var isSaving = false
    @State private var focusRequest = UUID()
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            DraftField(
                name: "Status name", prompt: "Status name", text: name, focusRequest: focusRequest, isFocused: $isFocused
            )
            .onSubmit(add)
            .onExitCommand { if !isSaving { window.newStatus = nil } }
            .padding(.horizontal, Space.md)
            .frame(height: 40)
            .background(Color.card, in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentInk) }
            if let error = window.newStatus?.error { ErrorNote(title: "The status was not added", message: error) }
        }
    }

    private var name: Binding<String> {
        Binding { window.newStatus?.name ?? "" } set: { window.newStatus?.name = $0 }
    }

    private func add() {
        guard !isSaving, let name = window.newStatus?.name, !name.singleLine.isEmpty else { return }
        isSaving = true
        Task {
            do {
                try await model.editProject(project) { try $0.addStatus(name) }
                if window.newStatus?.project == project { window.newStatus = nil }
            } catch {
                if window.newStatus?.project == project { window.newStatus?.error = error.localizedDescription }
                focusRequest = UUID()
                AccessibilityNotification.Announcement(error.localizedDescription).post()
            }
            isSaving = false
        }
    }
}
