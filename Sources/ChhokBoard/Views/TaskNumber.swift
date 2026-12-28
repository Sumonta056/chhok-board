import AppKit
import ChhokBoardKit
import SwiftUI

extension BoardTask {
    func copyName(in project: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("\(project)/\(name.dropFirst("Task : ".count))", forType: .string)
    }
}

struct TaskLabel<Content: View>: View {
    var back = Color.field
    var ink = Color.second
    @ViewBuilder let content: Content

    var body: some View {
        content
            .foregroundStyle(ink)
            .padding(.horizontal, Space.sm)
            .frame(minHeight: 24)
            .background(back, in: .rect(cornerRadius: 6))
    }
}

struct TaskNumber: View {
    let task: BoardTask

    var body: some View {
        Text(task.name)
            .text(12, line: 16)
            .monospacedDigit()
            .lineLimit(1)
            .truncationMode(.middle)
    }
}

struct CopyNumberButton: View {
    let key: TaskKey
    let task: BoardTask

    @State private var isHovered = false
    @State private var copies = 0
    @State private var isCopied = false

    var body: some View {
        Button {
            task.copyName(in: key.project)
            copies += 1
        } label: {
            TaskLabel(back: isHovered ? .raised : .field, ink: .ink) {
                HStack(spacing: Space.xs) {
                    TaskNumber(task: task)
                    Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10, weight: .medium))
                        .frame(width: 12)
                }
            }
        }
        .buttonStyle(BareButtonStyle())
        .focusRing(radius: 6)
        .onHover { isHovered = $0 }
        .quickMotion(isHovered)
        .task(id: copies) {
            guard copies > 0 else { return }
            isCopied = true
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { isCopied = false }
        }
        .help(isCopied ? "Copied" : "Copy the task number")
        .accessibilityLabel("Copy the task number")
        .accessibilityValue(isCopied ? "\(task.name), copied" : task.name)
    }
}
