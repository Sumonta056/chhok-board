import Foundation

struct HistoryTimes: Sendable {
    var quiet: Duration = .seconds(5)
    var longest: Duration = .seconds(60)
}

struct UnkeptVersion: Identifiable, Sendable {
    let id = UUID()
    let path: String, text: String, message: String
    let isReplaced: Bool
}

extension BoardModel {
    public var hasUnkeptVersions: Bool { !unkeptVersions.isEmpty }

    public var waitsOnlyForHistory: Bool {
        hasUnkeptVersions && !hasUnsavedEdits && trashWork.isEmpty && !isChangingProject && !isAnswering
    }

    func commitWhenQuiet() {
        guard history != nil else { return }
        let now = ContinuousClock.now
        let first = firstUncommittedChange ?? now
        firstUncommittedChange = first
        let end = min(now + historyTimes.quiet, first + historyTimes.longest)
        commitTimer?.cancel()
        commitTimer = Task { [weak self] in
            try? await Task.sleep(until: end, clock: .continuous)
            guard !Task.isCancelled, let self else { return }
            firstUncommittedChange = nil
            startHistoryRound()
        }
    }

    func keepVersion(of conflict: TaskConflict) {
        keep(conflict.mineText, of: conflict, message: "Keep your version of \(conflict.mine.title.singleLine)")
    }

    func keepReplacedText(_ text: String, of conflict: TaskConflict) {
        keep(
            text, of: conflict, message: "Keep the replaced version of \(conflict.theirs.title.singleLine)", isReplaced: true
        )
    }

    private func keep(_ text: String, of conflict: TaskConflict, message: String, isReplaced: Bool = false) {
        guard history != nil else { return }
        let path = "\(conflict.key.project)/\(conflict.key.id).md"
        if unkeptVersions.last(where: { $0.path == path })?.text != text {
            unkeptVersions.append(UnkeptVersion(path: path, text: text, message: message, isReplaced: isReplaced))
        }
        startHistoryRound()
    }

    func finishHistory() async {
        await lastHistoryRound?.value
        if !unkeptVersions.isEmpty { await startHistoryRound().value }
    }

    @discardableResult
    private func startHistoryRound() -> Task<Void, Never> {
        if let waitingHistoryRound { return waitingHistoryRound }
        let previous = lastHistoryRound
        let round = Task {
            await previous?.value
            waitingHistoryRound = nil
            await updateHistory()
        }
        waitingHistoryRound = round
        lastHistoryRound = round
        return round
    }

    private func updateHistory() async {
        guard let history else { return }
        let versions = unkeptVersions
        await commitBoard(to: history)
        var failedPaths: Set<String> = []
        for version in versions where !failedPaths.contains(version.path) {
            do {
                try await history.record(version.text, at: version.path, message: version.message)
                unkeptVersions.removeAll { $0.id == version.id }
            } catch {
                failedPaths.insert(version.path)
                showHistoryError(error)
            }
        }
        if versions.contains(where: \.isReplaced) { await commitBoard(to: history) }
    }

    private func commitBoard(to history: GitHistory) async {
        do {
            try await history.commitAll("Update board")
        } catch {
            showHistoryError(error)
        }
    }

    private func showHistoryError(_ error: any Error) {
        guard !hasShownHistoryError, FileManager.default.fileExists(atPath: disk.root.path) else { return }
        hasShownHistoryError = true
        let text = "The app could not update the history and tries again later. \(error.localizedDescription.usefulLine)"
        historyNotice = Notice(text: text.count > 200 ? text.prefix(199) + "…" : text)
    }
}

private extension String {
    var usefulLine: String {
        let lines = split(whereSeparator: \.isNewline)
        let line = lines.first { $0.hasPrefix("error:") } ?? lines.first { $0.hasPrefix("fatal:") } ?? lines.first
        return line.map(String.init) ?? ""
    }
}
