extension BoardModel {
    func updateGuide() async {
        do {
            try await disk.writeGuide(keepingOldIn: history)
            guideProblem = nil
        } catch {
            let problem = error.localizedDescription
            guard problem != guideProblem, waitingNotice == nil else { return }
            guideProblem = problem
            if shownNotice == nil { notice = Notice(text: problem) } else { waitingNotice = Notice(text: problem) }
        }
    }
}
