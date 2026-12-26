import ChhokBoardKit
import SwiftUI

struct ProjectSettingsSheet: View {
    @State private var id: String
    private let isLocked: Bool

    @Environment(BoardModel.self) private var model
    @Environment(WindowState.self) private var window
    @Environment(\.dismiss) private var dismiss
    @State private var edits = NameEdits()
    @State private var target: StatusID?
    @State private var isRemoving = false
    @State private var errorCount = 0
    @State private var lastError: String?
    @State private var savedName: String?
    @State private var lastWork: Task<Void, Never>?
    @FocusState private var focus: NameEdits.Field?

    init(id: String, isLocked: Bool = AppPaths.isTest) {
        _id = State(initialValue: id)
        self.isLocked = isLocked
    }

    var body: some View {
        NaturalHeight {
            VStack(spacing: 0) {
                ScrollViewReader { scroll in
                    ScrollView { content(scroll) }
                        .scrollBounceBehavior(.basedOnSize)
                        .onChange(of: focus) { showFocus(in: scroll) }
                }
                .frame(minHeight: 64)
                Color.hairline.frame(height: 1)
                bottom.layoutPriority(1)
            }
        }
        .frame(width: 560)
        .background(Color.card)
        .onChange(of: focus) { old, _ in
            if let old { save(old) }
            if old != .newStatus { edits.forgetSentName() }
        }
        .onChange(of: model.project(id) == nil) { dismiss() }
        .onChange(of: model.project(id)?.name) { _, name in
            if name != savedName, focus == .project { DispatchQueue.main.async { FieldUndo.shared.clear() } }
            savedName = nil
        }
        .onChange(of: hasQuestionWithoutUse) {
            if hasQuestionWithoutUse { window.statusRemoval.end() }
        }
        .onAppear { model.actionError = nil }
        .onDisappear {
            model.actionError = nil
            window.statusRemoval = StatusRemoval()
        }
    }

    private func content(_ scroll: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            Text("Project settings")
                .text(18, line: 24, .semibold)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            if let project = model.project(id) {
                Group {
                    fields(project, scroll)
                    statuses(project, scroll)
                }
                .disabled(window.statusRemoval.question != nil)
            }
        }
        .padding(Space.xxl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .coordinateSpace(.named(FieldPlace.content))
    }

    private var bottom: some View {
        VStack(alignment: .trailing, spacing: Space.lg) {
            if let error = model.actionError {
                NaturalHeight {
                    ScrollView { ErrorNote(message: error) }
                        .scrollBounceBehavior(.basedOnSize)
                }
            }
            if let project = model.project(id), let status = window.statusRemoval.question, !isRemoving {
                question(status, in: project).id(status)
            }
            Button("Done") { if !isSecondClick { close() } }
                .buttonStyle(AccentButtonStyle())
                .focusRing(radius: 8)
                .keyboardShortcut(window.statusRemoval.question == nil ? .cancelAction : nil)
                .disabled(window.statusRemoval.question != nil)
        }
        .padding(.horizontal, Space.xxl)
        .padding(.vertical, Space.lg)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func showNoteProblem(in scroll: ScrollViewProxy) {
        DispatchQueue.main.async {
            DispatchQueue.main.async { scroll.scrollTo(AgentNote.problemID) }
        }
    }

    private func showFocus(in scroll: ScrollViewProxy) {
        DispatchQueue.main.async { if let focus { scroll.scrollTo(focus) } }
    }

    private func fields(_ project: BoardProject, _ scroll: ScrollViewProxy) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: Space.md, verticalSpacing: Space.md) {
            GridRow {
                FieldLabel("Name", width: 112)
                nameField("Project name", for: .project, value: project.name, scroll)
            }
            GridRow {
                FieldLabel("Linked repository", width: 112)
                LinkedFolderField(folder: Binding { project.repository } set: { folder in
                    change { $0.repository = folder }
                })
            }
            if let repository = project.repository {
                GridRow {
                    FieldLabel("Agent note", width: 112)
                    VStack(alignment: .leading, spacing: Space.sm) {
                        AgentNote(
                            AgentGuide.repositoryNote(root: AppPaths.root.path, project: project),
                            home: AppPaths.home, repository: repository, isLocked: isLocked,
                            onProblem: { showNoteProblem(in: scroll) }
                        )
                        Text("Your team can see this change in git")
                            .text(13, line: 20)
                            .foregroundStyle(Color.second)
                    }
                }
            }
        }
    }

    private func statuses(_ project: BoardProject, _ scroll: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("Statuses")
                .text(13, line: 20)
                .foregroundStyle(Color.second)
                .accessibilityAddTraits(.isHeader)
            ForEach(rows(of: project)) { row in
                view(of: row, in: project, scroll)
            }
            HStack(spacing: Space.sm) {
                nameField("New status", for: .newStatus, value: "", scroll)
                Button("Add status") { save(.newStatus, isRequested: true) }
                    .buttonStyle(FieldButtonStyle())
                    .focusRing(radius: 8)
            }
        }
    }

    private func rows(of project: BoardProject) -> [StatusRow] {
        project.statuses.enumerated().map { index, status in
            StatusRow(id: model.statusID(of: status.name, in: id), index: index, status: status)
        }
    }

    private func view(of row: StatusRow, in project: BoardProject, _ scroll: ScrollViewProxy) -> some View {
        let status = row.status
        return HStack(spacing: Space.sm) {
            ColorMenu(status: status, project: project) { color in
                change(row.id) { $0.setColor(color, for: $1) }
            }
            nameField("Status name", for: .status(row.id), value: status.name, scroll)
            Toggle("Closed", isOn: Binding { status.closed } set: { closed in
                change(row.id) { try $0.setClosed(closed, for: $1) }
            })
            .toggleStyle(.checkbox)
            .tint(.accent)
            .text(13, line: 20)
            .foregroundStyle(Color.second)
            .help("Tasks in a closed status are finished")
            .accessibilityLabel("\(status.name) is closed")
            RowButton(name: "Move \(status.name) up", symbol: "chevron.up") { move(row.id, by: -1) }
                .disabled(row.index == 0)
            RowButton(name: "Move \(status.name) down", symbol: "chevron.down") { move(row.id, by: 1) }
                .disabled(row.index == project.statuses.count - 1)
            RowButton(name: "Remove \(status.name)", symbol: "xmark") { askToRemove(row.id) }
                .disabled(!window.statusRemoval.isFree)
        }
    }

    private func nameField(
        _ name: String, for field: NameEdits.Field, value: String, _ scroll: ScrollViewProxy
    ) -> some View {
        TextField(name, text: text(of: field, value: value), prompt: Text(name).foregroundStyle(Color.muted))
            .textFieldStyle(.plain)
            .font(.ui(14))
            .foregroundStyle(Color.ink)
            .focused($focus, equals: field)
            .onSubmit { save(field, isRequested: true) }
            .onExitCommand { discard(field) }
            .accessibilityLabel(name)
            .padding(.horizontal, Space.sm)
            .frame(height: 32)
            .background(Color.field, in: .rect(cornerRadius: 8))
            .focusRing(radius: 8, isShown: focus == field)
            .scrollTarget(field)
            .onGeometryChange(for: FieldPlace.self) { FieldPlace($0) } action: { old, new in
                if focus == field, old.isVisible, !new.isVisible, old.offset == new.offset { showFocus(in: scroll) }
            }
    }

    private var hasQuestionWithoutUse: Bool {
        guard !isRemoving, let status = window.statusRemoval.question else { return false }
        return !model.isUsed(model.statusName(of: status), in: id)
    }

    private func question(_ status: StatusID, in project: BoardProject) -> some View {
        let others = rows(of: project).map(\.id).filter { $0 != status }
        let target = target.flatMap { others.contains($0) ? $0 : nil } ?? others.first
        let count = model.taskCount(of: model.statusName(of: status), in: id)
        let label = switch count {
        case 0: "Replace it with"
        case 1: "Move 1 task to"
        default: "Move \(count) tasks to"
        }
        return HStack(spacing: Space.sm) {
            Text(label)
                .text(14, line: 20, .semibold)
                .foregroundStyle(Color.ink)
                .fixedSize()
            ChoiceMenu(
                name: label, value: target.map(model.statusName) ?? "",
                options: others, selection: Binding { target ?? status } set: { self.target = $0 }
            ) { model.statusName(of: $0) }
            Button("Cancel") { window.statusRemoval.end() }
                .buttonStyle(FieldButtonStyle())
                .focusRing(radius: 8)
                .keyboardShortcut(.cancelAction)
            Button("Remove status") { if let target { remove(status, movingTasksTo: target) } }
                .buttonStyle(AccentButtonStyle())
                .focusRing(radius: 8)
                .keyboardShortcut(.defaultAction)
        }
        .padding(Space.md)
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.hairline) }
        .accessibilityElement(children: .contain)
    }

    private func text(of field: NameEdits.Field, value: String) -> Binding<String> {
        Binding { edits.text(of: field) ?? value } set: { text in
            if text != edits.text(of: field) ?? value { edits.type(text, in: field) }
        }
    }

    private func run(_ step: @escaping () async -> Void) {
        let last = lastWork
        lastWork = Task {
            await last?.value
            await step()
        }
    }

    private func attempt(_ step: () async throws -> Void) async -> String? {
        do {
            try await step()
            return nil
        } catch {
            AccessibilityNotification.Announcement(error.localizedDescription).post()
            return error.localizedDescription
        }
    }

    private func report(_ error: String?) {
        if let error {
            errorCount += 1
            lastError = error
        }
        model.actionError = error ?? edits.error
    }

    private func change(_ change: @escaping (inout BoardProject) throws -> Void) {
        run { report(await attempt { try await model.editProject(id, change) }) }
    }

    private func change(_ status: StatusID, _ change: @escaping (inout BoardProject, String) throws -> Void) {
        run { report(await attempt { try await model.editStatus(status, change) }) }
    }

    private func move(_ status: StatusID, by step: Int) {
        change(status) { project, name in
            guard let index = project.statuses.firstIndex(where: { $0.name == name }) else { return }
            project.moveStatus(from: index, to: index + step)
        }
    }

    private func save(_ field: NameEdits.Field, isRequested: Bool = false) {
        guard let text = edits.send(field, isRequested: isRequested) else { return }
        run {
            var isGone = false
            let error = await attempt {
                switch field {
                case .project:
                    savedName = text.singleLine.cleanName
                    try await model.editProject(id) { $0.name = text }
                case .status(let status): try await model.renameStatus(model.existingName(of: status), to: text, in: id)
                case .newStatus: try await model.editProject(id) { try $0.addStatus(text) }
                }
            }
            if case .status(let status) = field { isGone = !model.hasStatus(status) }
            edits.finish(field, text: text, error: error, isGone: isGone)
            report(error)
        }
    }

    private func discard(_ field: NameEdits.Field) {
        guard edits.discard(field) else { return close() }
        model.actionError = edits.error
    }

    private var isSecondClick: Bool {
        guard let event = NSApp.currentEvent, event.type == .leftMouseUp else { return false }
        return event.clickCount > 1
    }

    private func askToRemove(_ status: StatusID) {
        guard !isSecondClick, window.statusRemoval.start(status) else { return }
        _ = edits.discard(.status(status))
        run {
            var isRemoved = false
            let error = await attempt {
                isRemoved = try await model.removeStatusIfEmpty(model.existingName(of: status), in: id)
            }
            let name = model.statusName(of: status)
            let isKept = error == nil && !isRemoved
            let asks = isKept && model.isUsed(name, in: id)
            if asks { target = nil }
            report(isKept && !asks ? reasonToStay(name) : error)
            window.statusRemoval.finishCheck(asks: asks)
        }
    }

    private func reasonToStay(_ name: String) -> String {
        let text = model.saveError(ofTasksLeaving: name, in: id)
            .map { "The Status stays, because a Task cannot be saved: \($0)" }
            ?? "The Status stays, because the file of a Task still has it."
        AccessibilityNotification.Announcement(text).post()
        return text
    }

    private func remove(_ status: StatusID, movingTasksTo other: StatusID) {
        guard !isRemoving else { return }
        isRemoving = true
        run {
            report(await attempt {
                try await model.removeStatus(
                    model.existingName(of: status), movingTasksTo: model.existingName(of: other), in: id
                )
            })
            window.statusRemoval.end()
            isRemoving = false
        }
    }

    private func close() {
        for field in edits.unsavedFields { save(field) }
        let count = errorCount
        run {
            if errorCount > count, model.actionError == nil { model.actionError = lastError }
            if edits.unsavedFields.isEmpty, errorCount == count, window.statusRemoval.question == nil { dismiss() }
        }
    }
}

nonisolated private struct FieldPlace: Equatable {
    static let content = "projectSettingsContent"

    let isVisible: Bool
    let offset: Double

    init(_ field: GeometryProxy) {
        let area = field.bounds(of: .scrollView) ?? .infinite
        isVisible = area.minY <= 0.5 && area.maxY >= field.size.height - 0.5
        offset = (field.frame(in: .named(Self.content)).minY + area.minY).rounded()
    }
}

extension View {
    func scrollTarget(_ id: some Hashable) -> some View {
        background { Color.clear.id(id).padding(-Space.sm) }
    }
}

private struct NaturalHeight: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let natural = subviews.reduce(CGSize.zero) { size, view in
            let next = view.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
            return CGSize(width: max(size.width, next.width), height: max(size.height, next.height))
        }
        return CGSize(width: natural.width, height: min(natural.height, proposal.height ?? .infinity))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews { view.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
    }
}

private struct StatusRow: Identifiable {
    let id: StatusID
    let index: Int
    let status: BoardStatus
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
