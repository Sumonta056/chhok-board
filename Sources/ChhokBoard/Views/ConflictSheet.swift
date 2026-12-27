import ChhokBoardKit
import SwiftUI

struct ConflictSheet: View {
    let key: TaskKey
    var maximumHeight = 528.0

    @Environment(BoardModel.self) private var model
    @Environment(WindowState.self) private var window
    @State private var last: TaskConflict?
    @State private var endOfDoubleClick: ContinuousClock.Instant?
    @State private var lastClick: TimeInterval?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let conflict = model.conflicts[key] ?? last {
                top(conflict)
                if conflict.fields.count == 1 {
                    ConflictSides(conflict: conflict, field: conflict.fields[0], limit: .infinity, keep: keep)
                } else {
                    ScrollView { rows(conflict) }
                        .scrollIndicatorsFlash(onAppear: true)
                        .padding(.horizontal, -Space.xs)
                }
                if let error = model.actionError {
                    ErrorNote(title: "Your answer was not saved", message: error)
                        .padding(.top, Space.lg)
                }
                Text(footnote)
                    .text(13, line: 20)
                    .foregroundStyle(Color.second)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Space.lg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .top) { Color.hairline.frame(height: 1) }
                    .padding(.top, Space.lg)
            }
        }
        .padding(Space.xxl)
        .frame(width: 760)
        .frame(maxHeight: maximumHeight)
        .background(Color.card)
        .onAppear { model.actionError = nil }
        .onDisappear { model.actionError = nil }
        .onChange(of: model.conflicts[key], initial: true) { _, conflict in
            if let conflict { last = conflict } else { closeAfterDoubleClick() }
        }
    }

    private func top(_ conflict: TaskConflict) -> some View {
        HStack(alignment: .top, spacing: Space.md) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(conflict.fields.count == 1
                    ? "Which \(conflict.fields[0].name) do you want to keep?" : "Which versions do you want to keep?")
                    .text(18, line: 24, .semibold)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(model.tasks[key]?.title ?? conflict.theirs.title)
                    .text(14, line: 20)
                    .foregroundStyle(Color.second)
                    .lineLimit(2)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .medium))
            }
            .buttonStyle(FieldButtonStyle(isSquare: true))
            .focusRing(radius: 8)
            .keyboardShortcut(.cancelAction)
            .help("Close")
            .accessibilityLabel("Close")
        }
        .padding(.bottom, Space.xl)
    }

    private func rows(_ conflict: TaskConflict) -> some View {
        VStack(alignment: .leading, spacing: Space.xxl) {
            ForEach(conflict.fields, id: \.self) { field in
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text(field.title)
                        .text(14, line: 20, .semibold)
                        .foregroundStyle(Color.ink)
                        .accessibilityAddTraits(.isHeader)
                    ConflictSides(conflict: conflict, field: field, limit: 160, keep: keep)
                }
            }
        }
        .padding(Space.xs)
    }

    private var footnote: String {
        let merged = "Changes to other fields are already merged."
        return model.hasUnkeptVersions ? merged : merged + " Git history keeps the version that you do not choose."
    }

    private func keep(_ field: TaskField, _ side: Side) {
        if let click = NSApp.currentEvent, [.leftMouseDown, .leftMouseUp].contains(click.type), click.timestamp != lastClick {
            let isRepeated = click.clickCount > 1 && isInDoubleClick
            lastClick = click.timestamp
            endOfDoubleClick = .now + .seconds(NSEvent.doubleClickInterval)
            if isRepeated { return }
        }
        Task {
            await model.resolve(key, choosing: [field: side])
            if let error = model.actionError {
                AccessibilityNotification.Announcement("Your answer was not saved. \(error)").post()
            }
        }
    }

    private var isInDoubleClick: Bool {
        endOfDoubleClick.map { .now < $0 } ?? false
    }

    private func closeAfterDoubleClick() {
        guard isInDoubleClick else { return close() }
        Task {
            while isInDoubleClick, let endOfDoubleClick { try? await Task.sleep(until: endOfDoubleClick, clock: .continuous) }
            if model.conflicts[key] == nil { close() }
        }
    }

    private func close() {
        if window.comparedTask == key { window.comparedTask = nil }
    }
}

private struct ConflictSides: View {
    let conflict: TaskConflict
    let field: TaskField
    let limit: Double
    let keep: (TaskField, Side) -> Void

    @Environment(BoardModel.self) private var model
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(alignment: .top, spacing: Space.lg) {
                side("Your version", of: conflict.mine, button: "Keep my version", .mine)
                side("Version on disk", of: conflict.theirs, button: "Keep this version", .theirs)
            }
            if looksTheSame {
                Text("The versions differ only in spaces or line breaks.")
                    .text(13, line: 20)
                    .foregroundStyle(Color.second)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var attachments: [Attachment] { model.attachments[conflict.key] ?? [] }

    private var showsPages: Bool {
        field == .description
            && !PageLook.isSame(conflict.mine.description, conflict.theirs.description, attachments: attachments)
    }

    private var looksTheSame: Bool {
        let texts = [conflict.mine, conflict.theirs].map { field.text(of: $0, locale: locale).filter { !$0.isWhitespace } }
        return texts[0] == texts[1]
    }

    private func side(_ name: String, of task: BoardTask, button: String, _ side: Side) -> some View {
        let text = field.text(of: task, locale: locale)
        let isEmpty = text.allSatisfy(\.isWhitespace)
        return VStack(alignment: .leading, spacing: 0) {
            Text(name)
                .text(13, line: 20, .semibold)
                .foregroundStyle(Color.ink)
                .padding(.bottom, Space.sm)
            ScrollView {
                Group {
                    if showsPages, !isEmpty {
                        MarkdownPreview(task.description, attachments: attachments, onToggle: nil)
                    } else {
                        Text(isEmpty ? "Empty" : text)
                            .text(14, line: 22)
                            .foregroundStyle(isEmpty ? Color.muted : .ink)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(Space.md)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(minHeight: field == .description ? 96 : 46, maxHeight: limit)
            .background(Color.field, in: .rect(cornerRadius: 8))
            Button { keep(field, side) } label: { Text(button).frame(maxWidth: .infinity) }
                .buttonStyle(FieldButtonStyle())
                .focusRing(radius: 8)
                .accessibilityLabel("\(button) of the \(field.name)")
                .padding(.top, Space.md)
        }
        .frame(maxWidth: .infinity)
    }
}

private extension TaskField {
    var title: String { name.prefix(1).uppercased() + name.dropFirst() }

    func text(of task: BoardTask, locale: Locale) -> String {
        switch self {
        case .title: task.title
        case .status: task.status
        case .priority: task.priority.rawValue.capitalized
        case .tags: task.tags.joined(separator: ", ")
        case .due:
            task.due.map {
                "\(DueText.text(for: $0.day, today: AppPaths.today, late: false, locale: locale)), reminder at \($0.remind.text)"
            } ?? ""
        case .checklist: task.checklist.map { "\($0.done ? "☑" : "☐") \($0.text)" }.joined(separator: "\n")
        case .description: task.description.trimmingCharacters(in: .newlines)
        case .order: ""
        }
    }
}
