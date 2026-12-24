import ChhokBoardKit
import SwiftUI

struct ProjectSettingsSheet: View {
    let id: String

    @Environment(BoardModel.self) private var model
    @Environment(WindowState.self) private var window
    @Environment(\.dismiss) private var dismiss
    @State private var edit: NameEdit?
    @State private var target = ""
    @State private var lastWork: Task<Void, Never>?
    @FocusState private var focus: NameEdit.Field?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            Text("Project settings")
                .text(18, line: 24, .semibold)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            if let project = model.project(id) {
                Group {
                    fields(project)
                    statuses(project)
                }
                .disabled(window.statusToRemove != nil)
                if let status = window.statusToRemove { question(status, in: project) }
            }
            if let error = model.actionError { ErrorNote(message: error) }
            HStack {
                Spacer()
                Button("Done", action: close)
                    .buttonStyle(AccentButtonStyle())
                    .focusRing(radius: 8)
                    .keyboardShortcut(window.statusToRemove == nil ? .cancelAction : nil)
                    .disabled(window.statusToRemove != nil)
            }
        }
        .padding(Space.xxl)
        .frame(width: 560)
        .background(Color.card)
        .onChange(of: focus) { old, _ in
            if let old { run { await commit(old) } }
        }
        .onChange(of: model.project(id) == nil) { dismiss() }
        .onAppear { model.actionError = nil }
        .onDisappear {
            model.actionError = nil
            window.statusToRemove = nil
        }
    }

    private func fields(_ project: BoardProject) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: Space.md, verticalSpacing: Space.md) {
            GridRow {
                FieldLabel("Name", width: 112)
                nameField("Project name", for: .project, value: project.name)
            }
            GridRow {
                FieldLabel("Linked repository", width: 112)
                LinkedFolderField(folder: Binding { project.repository } set: { folder in
                    change { $0.repository = folder }
                })
            }
        }
    }

    private func statuses(_ project: BoardProject) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("Statuses")
                .text(13, line: 20)
                .foregroundStyle(Color.second)
                .accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(spacing: Space.sm) {
                    ForEach(Array(project.statuses.enumerated()), id: \.element.id) { index, status in
                        row(status, at: index, in: project)
                    }
                }
                .padding(Space.xs)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(Double(project.statuses.count) * 40, 260))
            .padding(-Space.xs)
            HStack(spacing: Space.sm) {
                nameField("New status", for: .new, value: "")
                Button("Add status") { run { await commit(.new, isRequested: true) } }
                    .buttonStyle(FieldButtonStyle())
                    .focusRing(radius: 8)
            }
        }
    }

    private func row(_ status: BoardStatus, at index: Int, in project: BoardProject) -> some View {
        HStack(spacing: Space.sm) {
            ColorMenu(status: status, project: project) { color in
                change { $0.setColor(color, for: status.name) }
            }
            nameField("Status name", for: .status(status.name), value: status.name)
            Toggle("Closed", isOn: Binding { status.closed } set: { closed in
                change { try $0.setClosed(closed, for: status.name) }
            })
            .toggleStyle(.checkbox)
            .tint(.accent)
            .text(13, line: 20)
            .foregroundStyle(Color.second)
            .help("Tasks in a closed status are finished")
            .accessibilityLabel("\(status.name) is closed")
            RowButton(name: "Move \(status.name) up", symbol: "chevron.up") { move(status.name, by: -1) }
                .disabled(index == 0)
            RowButton(name: "Move \(status.name) down", symbol: "chevron.down") { move(status.name, by: 1) }
                .disabled(index == project.statuses.count - 1)
            RowButton(name: "Remove \(status.name)", symbol: "xmark") { askToRemove(status.name) }
        }
    }

    private func nameField(_ name: String, for field: NameEdit.Field, value: String) -> some View {
        TextField(name, text: text(of: field, value: value), prompt: Text(name).foregroundStyle(Color.muted))
            .textFieldStyle(.plain)
            .font(.ui(14))
            .foregroundStyle(Color.ink)
            .focused($focus, equals: field)
            .onSubmit { run { await commit(field, isRequested: true) } }
            .onExitCommand { discard(field) }
            .accessibilityLabel(name)
            .padding(.horizontal, Space.sm)
            .frame(height: 32)
            .background(Color.field, in: .rect(cornerRadius: 8))
            .focusRing(radius: 8, isShown: focus == field)
    }

    private func question(_ status: String, in project: BoardProject) -> some View {
        let count = model.taskCount(of: status, in: id)
        let label = count == 1 ? "Move 1 task to" : "Move \(count) tasks to"
        return HStack(spacing: Space.sm) {
            Text(label)
                .text(14, line: 20, .semibold)
                .foregroundStyle(Color.ink)
                .fixedSize()
            ChoiceMenu(
                name: label, value: target,
                options: project.statuses.map(\.name).filter { $0 != status }, selection: $target
            ) { $0 }
            Button("Cancel") { window.statusToRemove = nil }
                .buttonStyle(FieldButtonStyle())
                .focusRing(radius: 8)
                .keyboardShortcut(.cancelAction)
            Button("Remove status") { remove(status, movingTasksTo: target) }
                .buttonStyle(AccentButtonStyle())
                .focusRing(radius: 8)
                .keyboardShortcut(.defaultAction)
        }
        .padding(Space.md)
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.hairline) }
        .accessibilityElement(children: .contain)
        .onAppear { target = project.statuses.first { $0.name != status }?.name ?? "" }
    }

    private func text(of field: NameEdit.Field, value: String) -> Binding<String> {
        Binding { edit?.field == field ? edit?.text ?? value : value } set: { text in
            if text != value || edit?.field == field { edit = NameEdit(field: field, text: text) }
        }
    }

    private func run(_ step: @escaping () async -> Void) {
        let last = lastWork
        lastWork = Task {
            await last?.value
            await step()
        }
    }

    private func attempt(_ step: () async throws -> Void) async -> Bool {
        do {
            try await step()
            model.actionError = nil
            return true
        } catch {
            model.actionError = error.localizedDescription
            AccessibilityNotification.Announcement(error.localizedDescription).post()
            return false
        }
    }

    private func change(_ change: @escaping (inout BoardProject) throws -> Void) {
        run { _ = await attempt { try await model.editProject(id, change) } }
    }

    private func move(_ name: String, by step: Int) {
        change { project in
            guard let index = project.statuses.firstIndex(where: { $0.name == name }) else { return }
            project.moveStatus(from: index, to: index + step)
        }
    }

    @discardableResult
    private func commit(_ field: NameEdit.Field, isRequested: Bool = false) async -> Bool {
        let sent = edit?.field == field ? edit : nil
        let text = sent?.text ?? ""
        if field == .new, text.singleLine.isEmpty, !isRequested { return true }
        guard sent != nil || field == .new else { return true }
        let index = model.project(id)?.statuses.firstIndex { field == .status($0.name) }
        let isDone = await attempt {
            switch field {
            case .project: try await model.editProject(id) { $0.name = text }
            case .status(let name): try await model.renameStatus(name, to: text, in: id)
            case .new: try await model.editProject(id) { try $0.addStatus(text) }
            }
        }
        if isDone, edit == sent { edit = nil }
        if isDone, isRequested, focus == nil || focus == field, let index,
           let statuses = model.project(id)?.statuses, statuses.indices.contains(index) {
            focus = .status(statuses[index].name)
        }
        return isDone
    }

    private func discard(_ field: NameEdit.Field) {
        guard edit?.field == field else { return close() }
        edit = nil
        model.actionError = nil
    }

    private func askToRemove(_ name: String) {
        if edit?.field == .status(name) { edit = nil }
        run {
            guard await attempt({
                var project = model.project(id)
                try project?.removeStatus(name)
            }) else { return }
            if model.taskCount(of: name, in: id) > 0 {
                window.statusToRemove = name
            } else if let other = model.project(id)?.statuses.first(where: { $0.name != name }) {
                remove(name, movingTasksTo: other.name)
            }
        }
    }

    private func remove(_ name: String, movingTasksTo other: String) {
        window.statusToRemove = nil
        run { _ = await attempt { try await model.removeStatus(name, movingTasksTo: other, in: id) } }
    }

    private func close() {
        run {
            if let field = edit?.field, await !commit(field) { return }
            dismiss()
        }
    }
}

private struct NameEdit: Equatable {
    enum Field: Hashable {
        case project, status(String), new
    }

    let field: Field
    let text: String
}

private struct RowButton: View {
    let name: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 16, height: 16)
        }
        .buttonStyle(FieldButtonStyle(isSquare: true))
        .focusRing(radius: 8)
        .help(name)
        .accessibilityLabel(name)
    }
}

private struct ColorMenu: View {
    let status: BoardStatus
    let project: BoardProject
    let select: (StatusColor) -> Void

    var body: some View {
        Menu {
            Picker("Color", selection: Binding { status.color } set: { select($0) }) {
                ForEach(StatusColor.allCases, id: \.self) { color in
                    Label {
                        Text(color.rawValue.capitalized)
                    } icon: {
                        Image(nsImage: color.swatch)
                    }
                    .tag(color)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            StatusGlyph(status, in: project)
                .accessibilityElement()
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(FieldButtonStyle(isSquare: true))
        .fixedSize()
        .focusRing(radius: 8)
        .help("Color of \(status.name)")
        .accessibilityLabel("Color of \(status.name)")
        .accessibilityValue(status.color.rawValue.capitalized)
    }
}

private extension StatusColor {
    var swatch: NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { area in
            NSColor(color).setFill()
            NSBezierPath(ovalIn: area).fill()
            return true
        }
    }
}
