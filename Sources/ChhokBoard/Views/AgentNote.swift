import AppKit
import ChhokBoardKit
import SwiftUI

struct AgentNote: View {
    static let problemID = "agentNoteProblem"

    let note: String
    let home: URL
    let repository: String?
    let isLocked: Bool
    let onProblem: () -> Void

    @State private var files: [NoteFile] = []
    @State private var isMissing = false
    @State private var isWorking = false
    @State private var refreshCount = 0
    @State private var problem: NoteProblem?

    init(_ note: String, home: URL, repository: String? = nil, isLocked: Bool, onProblem: @escaping () -> Void = {}) {
        self.note = note
        self.home = home
        self.repository = repository
        self.isLocked = isLocked
        self.onProblem = onProblem
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text(NoteBlock.adding(note, to: "").trimmingCharacters(in: .newlines))
                .font(.code(12))
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(Space.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.field, in: .rect(cornerRadius: 8))
            ForEach(files) { row(of: $0) }
            if let problem { ErrorNote(title: problem.title, message: problem.message).scrollTarget(Self.problemID) }
        }
        .task(id: Refresh(repository: repository, count: refreshCount)) { await refresh() }
        .onChange(of: repository) { problem = nil }
        .onChange(of: problem) { if problem != nil { onProblem() } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            refreshCount += 1
        }
    }

    private func row(of file: NoteFile) -> some View {
        let path = path(of: file.url)
        return HStack(spacing: Space.md) {
            VStack(alignment: .leading, spacing: 0) {
                Text(path)
                    .text(14, line: 20)
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(file.url.path.homeRelativePath)
                Text(file.state.text)
                    .text(13, line: 20)
                    .foregroundStyle(Color.second)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            HStack(spacing: Space.sm) {
                ForEach(NoteAction.actions(for: file.state), id: \.self) { action in
                    Button(action.name) { run(action, on: file) }
                        .buttonStyle(FieldButtonStyle())
                        .focusRing(radius: 8)
                        .fixedSize()
                        .accessibilityLabel("\(action.name) \(action.preposition) \(path)")
                }
            }
            .disabled(isLocked || isMissing || isWorking)
        }
    }

    private func path(of file: URL) -> String {
        if repository != nil { return file.lastPathComponent }
        guard file.path.hasPrefix(home.path + "/") else { return file.path.homeRelativePath }
        return "~" + file.path.dropFirst(home.path.count)
    }

    private func refresh() async {
        let isMissing = await repository?.isMissingFolder() ?? false
        let files = await NoteFile.all(note, home: home, repository: repository)
        guard !Task.isCancelled else { return }
        self.isMissing = isMissing
        self.files = files
    }

    private func run(_ action: NoteAction, on file: NoteFile) {
        guard !isWorking, NSApp.currentEvent?.isSecondClick != true else { return }
        isWorking = true
        Task {
            problem = nil
            if let message = await file.run(action, note, home: home, repository: repository) {
                let path = path(of: file.url)
                let title = "The note was not \(action.pastName) \(action.preposition) \(path)"
                problem = NoteProblem(title: title, message: message)
                AccessibilityNotification.Announcement("\(title). \(message)").post()
            }
            await refresh()
            refreshCount += 1
            isWorking = false
        }
    }
}

private struct Refresh: Equatable {
    let repository: String?
    let count: Int
}

private struct NoteProblem: Equatable {
    let title: String
    let message: String
}

nonisolated private enum NoteAction: Sendable {
    case add, update, remove

    static func actions(for state: NoteState) -> [NoteAction] {
        switch state {
        case .missing: [.add]
        case .different: [.update, .remove]
        case .current: [.remove]
        }
    }

    var name: String {
        switch self {
        case .add: "Add note"
        case .update: "Update note"
        case .remove: "Remove note"
        }
    }

    var pastName: String {
        switch self {
        case .add: "added"
        case .update: "updated"
        case .remove: "removed"
        }
    }

    var preposition: String {
        switch self {
        case .add: "to"
        case .update: "in"
        case .remove: "from"
        }
    }
}

private extension NoteState {
    var text: String {
        switch self {
        case .missing: "No note"
        case .different: "Has a different note"
        case .current: "Has the note"
        }
    }
}

nonisolated private struct NoteFile: Identifiable, Sendable {
    let url: URL
    let state: NoteState

    var id: URL { url }

    @concurrent
    static func all(_ note: String, home: URL, repository: String?) async -> [NoteFile] {
        let installer = NoteInstaller(home: home)
        let files = repository.map {
            installer.repositoryFiles(in: URL(filePath: $0.fullPath, directoryHint: .isDirectory))
        }
        return (files ?? installer.globalFiles).map { NoteFile(url: $0, state: installer.state(of: note, in: $0)) }
    }

    @concurrent
    func run(_ action: NoteAction, _ note: String, home: URL, repository: String?) async -> String? {
        if let repository, await repository.isMissingFolder() { return "The folder of the repository no longer exists." }
        do {
            let installer = NoteInstaller(home: home)
            switch action {
            case .add, .update: try installer.install(note, in: url, ifStateIs: state)
            case .remove: try installer.remove(note, from: url, ifStateIs: state)
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

private extension NSEvent {
    var isSecondClick: Bool { type == .leftMouseUp && clickCount > 1 }
}
