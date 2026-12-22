import AppKit
import ChhokBoardKit
import SwiftUI

struct NewProjectSheet: View {
    @Environment(BoardModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var icon = ProjectIcons.names[0]
    @State private var folder: String?
    @State private var isSaving = false
    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            Text("New project")
                .text(18, line: 24, .semibold)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            fields
            if let error = model.actionError { ErrorNote(message: error) }
            buttons
        }
        .padding(Space.xxl)
        .frame(width: 440)
        .background(Color.card)
        .interactiveDismissDisabled(isSaving)
        .onAppear {
            model.actionError = nil
            isNameFocused = true
        }
        .onDisappear { model.actionError = nil }
    }

    private var fields: some View {
        Grid(alignment: .leading, horizontalSpacing: Space.md, verticalSpacing: Space.md) {
            GridRow {
                FieldLabel("Name")
                TextField("Name", text: $name, prompt: Text("Project name").foregroundStyle(Color.muted))
                    .textFieldStyle(.plain)
                    .font(.ui(14))
                    .foregroundStyle(Color.ink)
                    .focused($isNameFocused)
                    .padding(.horizontal, Space.sm)
                    .frame(height: 32)
                    .background(Color.field, in: .rect(cornerRadius: 8))
                    .focusRing(radius: 8, isShown: isNameFocused)
            }
            GridRow(alignment: .top) {
                FieldLabel("Icon", height: 36)
                IconGrid(selection: $icon)
            }
            GridRow {
                FieldLabel("Linked repository")
                LinkedFolderField(folder: $folder)
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: Space.sm) {
            Spacer()
            Button("Cancel") { dismiss() }
                .buttonStyle(FieldButtonStyle())
                .focusRing(radius: 8)
                .keyboardShortcut(.cancelAction)
                .disabled(isSaving)
            Button("Create", action: create)
                .buttonStyle(AccentButtonStyle())
                .focusRing(radius: 8)
                .keyboardShortcut(.defaultAction)
                .disabled(name.singleLine.isEmpty)
        }
    }

    private func create() {
        guard !isSaving else { return }
        isSaving = true
        Task {
            await model.addProject(named: name, icon: icon, repository: folder)
            isSaving = false
            if let error = model.actionError {
                AccessibilityNotification.Announcement(error).post()
            } else {
                dismiss()
            }
        }
    }
}

private struct FieldLabel: View {
    private let text: String
    private let height: Double

    init(_ text: String, height: Double = 32) {
        self.text = text
        self.height = height
    }

    var body: some View {
        Text(text)
            .text(13, line: 20)
            .foregroundStyle(Color.second)
            .frame(width: 112, height: height, alignment: .leading)
            .accessibilityHidden(true)
    }
}

private struct IconGrid: View {
    @Binding var selection: String

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(36), spacing: Space.xs), count: 6), alignment: .leading, spacing: Space.xs) {
            ForEach(ProjectIcons.names, id: \.self) { name in
                IconButton(name: name, isSelected: name == selection) { selection = name }
            }
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Icon")
    }
}

private struct IconButton: View {
    let name: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            ProjectIcon(name)
                .foregroundStyle(isSelected ? Color.ink : .second)
                .frame(width: 36, height: 36)
                .background(background, in: .rect(cornerRadius: 6))
        }
        .buttonStyle(BareButtonStyle())
        .focusRing(radius: 6)
        .onHover { isHovered = $0 }
        .quickMotion(isHovered)
        .help(name.capitalized)
        .accessibilityLabel(name.capitalized)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var background: Color {
        if isSelected { return .raised }
        return isHovered ? .field : .clear
    }
}

private struct LinkedFolderField: View {
    @Binding var folder: String?

    var body: some View {
        HStack(spacing: Space.sm) {
            Button(action: choose) {
                Text(folder?.homeRelativePath ?? "Choose folder")
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .buttonStyle(FieldButtonStyle())
            .focusRing(radius: 8)
            .help(folder ?? "Link the code folder of this project")
            .accessibilityLabel("Linked repository")
            .accessibilityValue(folder?.homeRelativePath ?? "None")
            if folder != nil {
                Button {
                    folder = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(FieldButtonStyle(isSquare: true))
                .focusRing(radius: 8)
                .help("Remove the linked repository")
                .accessibilityLabel("Remove the linked repository")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.message = "Choose the code folder of this project"
        panel.prompt = "Choose"
        if let folder { panel.directoryURL = URL(filePath: folder, directoryHint: .isDirectory) }
        if panel.runModal() == .OK, let url = panel.url { folder = url.path }
    }
}

private struct ErrorNote: View {
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("The project was not created")
                .text(14, line: 20, .semibold)
                .foregroundStyle(Color.ink)
            Text(message)
                .text(13, line: 20)
                .foregroundStyle(Color.second)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentInk) }
        .accessibilityElement(children: .combine)
    }
}
