extension BoardModel {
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
