import ChhokBoardKit
import SwiftUI

struct NewProjectSheet: View {
    @Environment(BoardModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var icon = ProjectIcons.names[0]
    @State private var folder: String?
    @State private var isSaving = false
    @State private var focusRequest = UUID()
    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            Text("New project")
                .text(18, line: 24, .semibold)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            fields
            if let error = model.actionError { ErrorNote(title: "The project was not created", message: error) }
            buttons
        }
        .padding(Space.xxl)
        .frame(width: 440)
        .background(Color.card)
        .interactiveDismissDisabled(isSaving)
        .onAppear { model.actionError = nil }
        .onDisappear { model.actionError = nil }
    }

    private var fields: some View {
        Grid(alignment: .leading, horizontalSpacing: Space.md, verticalSpacing: Space.md) {
            GridRow {
                FieldLabel("Name", width: 112)
                DraftField(
                    name: "Project name", prompt: "Project name", text: $name, focusRequest: focusRequest, isFocused: $isNameFocused
                )
                    .padding(.horizontal, Space.sm)
                    .frame(height: 32)
                    .background(Color.field, in: .rect(cornerRadius: 8))
                    .focusRing(radius: 8, isShown: isNameFocused)
            }
            GridRow(alignment: .top) {
                FieldLabel("Icon", width: 112, height: 36)
                IconGrid(selection: icon) { icon = $0 }
            }
            GridRow {
                FieldLabel("Linked repository", width: 112)
                LinkedFolderField(folder: $folder)
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: Space.sm) {
            Spacer()
            Button("Cancel", action: close)
                .buttonStyle(FieldButtonStyle())
                .focusRing(radius: 8)
                .keyboardShortcut(.cancelAction)
                .disabled(isSaving)
            Button("Create", action: create)
                .buttonStyle(AccentButtonStyle())
                .focusRing(radius: 8)
                .keyboardShortcut(.defaultAction)
                .disabled(name.singleLine.cleanName.isEmpty)
        }
    }

    private func close() {
        isNameFocused = false
        dismiss()
    }

    private func create() {
        guard !isSaving else { return }
        isSaving = true
        Task {
            await model.addProject(named: name, icon: icon, repository: folder)
            isSaving = false
            if let error = model.actionError {
                focusRequest = UUID()
                AccessibilityNotification.Announcement(error).post()
            } else {
                close()
            }
        }
    }
}
