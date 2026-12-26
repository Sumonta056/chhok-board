extension BoardModel {
    public var notice: Notice? {
        get { shownNotice ?? historyNotice }
        set {
            if let newValue, newValue.undo == nil, shownNotice?.undo != nil {
                waitingNotice = newValue.waited
            } else if let newValue {
                shownNotice = newValue
            } else if shownNotice == nil {
                historyNotice = nil
            } else {
                shownNotice = waitingNotice
                waitingNotice = nil
            }
        }
    }

    func dropMessages(about key: TaskKey) {
        if waitingNotice?.task == key { waitingNotice = nil }
        if notice?.task == key, notice?.undo == nil { notice = nil }
    }

    public func closeNotice(_ notice: Notice) {
        if self.notice?.id == notice.id { self.notice = nil }
    }

    public func closeNoticeLater(
        _ notice: Notice, isVoiceOverOn: Bool,
        sleep: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) async {
        if isVoiceOverOn, notice.undo != nil { return }
        try? await sleep(.seconds(6))
        if !Task.isCancelled { closeNotice(notice) }
    }
}
