import AppKit
import ChhokBoardKit
import SwiftUI

struct AgentNote: View {
    let note: String
    let home: URL
    let repository: String?
    let isLocked: Bool

    @State private var files: [NoteFile] = []
    @State private var isMissing = false
    @State private var isWorking = false
    @State private var refreshCount = 0
    @State private var problem: NoteProblem?

    init(_ note: String, home: URL, repository: String? = nil, isLocked: Bool) {
        self.note = note
        self.home = home
        self.repository = repository
        self.isLocked = isLocked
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
            if let problem { ErrorNote(title: problem.title, message: problem.message) }
        }
        .task(id: Refresh(repository: repository, count: refreshCount)) { await refresh() }
        .onChange(of: repository) { problem = nil }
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
                Text(file.hasNote ? "Has the note" : "No note")
                    .text(13, line: 20)
                    .foregroundStyle(Color.second)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button(file.hasNote ? "Remove note" : "Add note") { change(file) }
                .buttonStyle(FieldButtonStyle())
                .focusRing(radius: 8)
                .fixedSize()
                .disabled(isLocked || isMissing || isWorking)
                .accessibilityLabel(file.hasNote ? "Remove note from \(path)" : "Add note to \(path)")
        }
    }

    private func path(of file: URL) -> String {
        if repository != nil { return file.lastPathComponent }
        guard file.path.hasPrefix(home.path + "/") else { return file.path.homeRelativePath }
        return "~" + file.path.dropFirst(home.path.count)
    }

    private func refresh() async {
        let isMissing = await repository?.isMissingFolder() ?? false
        let files = await NoteFile.all(home: home, repository: repository)
        guard !Task.isCancelled else { return }
        self.isMissing = isMissing
        self.files = files
    }

    private func change(_ file: NoteFile) {
        guard !isWorking, NSApp.currentEvent?.isSecondClick != true else { return }
        isWorking = true
        Task {
            problem = nil
            if let message = await file.change(note, home: home, repository: repository) {
                let path = path(of: file.url)
                let title = file.hasNote ? "The note was not removed from \(path)" : "The note was not added to \(path)"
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

private struct NoteProblem {
    let title: String
    let message: String
}

nonisolated private struct NoteFile: Identifiable, Sendable {
    let url: URL
    let hasNote: Bool

    var id: URL { url }

    @concurrent
    static func all(home: URL, repository: String?) async -> [NoteFile] {
        let installer = NoteInstaller(home: home)
        let files = repository.map {
            installer.repositoryFiles(in: URL(filePath: $0.fullPath, directoryHint: .isDirectory))
        }
        return (files ?? installer.globalFiles).map { NoteFile(url: $0, hasNote: installer.isInstalled(in: $0)) }
    }

    @concurrent
    func change(_ note: String, home: URL, repository: String?) async -> String? {
        if let repository, await repository.isMissingFolder() { return "The folder of the repository no longer exists." }
        do {
            let installer = NoteInstaller(home: home)
            if hasNote { try installer.remove(from: url) } else { try installer.install(note, in: url) }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

private extension NSEvent {
    var isSecondClick: Bool { type == .leftMouseUp && clickCount > 1 }
}
