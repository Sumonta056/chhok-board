import AppKit
import ChhokBoardKit
import SwiftUI

struct TaskPanel: View {
    let key: TaskKey
    let task: BoardTask

    @Environment(BoardModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                top
                    .padding(.trailing, -Space.sm)
                    .padding(.bottom, Space.md)
                if let conflict = model.conflicts[key] {
                    ConflictBanner(conflict: conflict)
                        .padding(.bottom, Space.lg)
                }
                TitleField(key: key, task: task)
                    .locked(.title, of: key)
                PropertyGrid(key: key, task: task)
                    .padding(.top, Space.xl)
                    .padding(.bottom, Space.xxl)
                PanelHeading("Description")
                DescriptionField(key: key, task: task)
                    .locked(.description, of: key)
                ChecklistView(key: key, items: task.checklist)
                    .locked(.checklist, of: key)
                    .padding(.top, Space.xxl)
                AttachmentGrid(key: key)
                    .padding(.top, Space.xxl)
            }
            .padding(.horizontal, Space.xxl)
            .padding(.top, Space.md)
            .padding(.bottom, 40)
        }
        .background(Color.card)
        .takesFiles(for: key)
        .overlay(alignment: .leading) { Color.hairline.frame(width: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Task")
        .disabled(model.isMovingToTrash(key))
        .onAppear {
            model.leaveFields = { [key] locked, fields in
                if locked == key { BoardFocus.shared.leave(fields) }
            }
        }
    }

    private var top: some View {
        HStack(spacing: Space.xs) {
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([AppPaths.root.appending(path: path)])
            } label: {
                Text(path)
                    .font(.code(12))
                    .foregroundStyle(Color.muted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .buttonStyle(BareButtonStyle())
            .focusRing(radius: 4)
            .help("Show \(path) in Finder")
            .accessibilityLabel("Show the file in Finder")
            .accessibilityValue(path)
            .frame(maxWidth: .infinity, alignment: .leading)
            PanelButton(name: "Move the task to the Trash", symbol: "trash") { model.finishLetterAndTrash(key) }
            PanelButton(name: "Close the task", symbol: "xmark") { model.openTask = nil }
        }
        .frame(height: 40)
    }

    private var path: String { "\(key.project)/\(key.id).md" }
}

struct PanelHeading: View {
    private let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .text(13, line: 20, .semibold)
            .foregroundStyle(Color.ink)
            .accessibilityAddTraits(.isHeader)
            .padding(.bottom, Space.sm)
    }
}

private struct PanelButton: View {
    let name: String
    let symbol: String
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.ink)
                .frame(width: 32, height: 32)
                .background(isHovered && isEnabled ? Color.raised : .clear, in: .rect(cornerRadius: 8))
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(BareButtonStyle())
        .focusRing(radius: 8)
        .onHover { isHovered = $0 }
        .quickMotion(isHovered)
        .help(name)
        .accessibilityLabel(name)
    }
}

private struct TitleField: View {
    let key: TaskKey
    let task: BoardTask

    @Environment(BoardModel.self) private var model
    @State private var isFocused = false

    var body: some View {
        LiveTextField(name: "Title", kind: .title, value: task.title, isFocused: $isFocused) {
            model.tasks[key]?.title
        } send: { text, first in
            model.setTitle(text, for: key, first: first)
        }
        .padding(.horizontal, -2)
        .focusRing(radius: 4, isShown: isFocused)
    }
}

private struct DescriptionField: View {
    let key: TaskKey
    let task: BoardTask

    @Environment(BoardModel.self) private var model
    @State private var isFocused = false

    var body: some View {
        LiveTextField(name: "Description", kind: .editor, value: task.description, isFocused: $isFocused) {
            model.tasks[key]?.description
        } send: { text, _ in
            model.setDescription(text, for: key)
        }
        .padding(.vertical, Space.md)
        .padding(.horizontal, 7)
        .background(Color.field, in: .rect(cornerRadius: 8))
        .focusRing(radius: 8, isShown: isFocused)
    }
}
