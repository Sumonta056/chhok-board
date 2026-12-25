import ChhokBoardKit
import Foundation
import Testing

@MainActor
final class NoticeTimer {
    private(set) var waits: [Duration] = []
    private var finished = 0
    private var running: Task<Void, Never>?

    func show(_ notice: Notice, in model: BoardModel, isVoiceOverOn: Bool) {
        running?.cancel()
        running = Task {
            await model.closeNoticeLater(notice, isVoiceOverOn: isVoiceOverOn, sleep: { try await self.sleep($0) })
        }
    }

    func settle() async {
        for _ in 0..<50 { await Task.yield() }
    }

    func wait(until isTrue: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(20)
        while !isTrue(), .now < end { try await Task.sleep(for: .milliseconds(5)) }
        try #require(isTrue())
    }

    func finishAll() async throws {
        await settle()
        finished = waits.count
        try await Task.sleep(for: .milliseconds(50))
        await settle()
    }

    private func sleep(_ duration: Duration) async throws {
        waits.append(duration)
        let number = waits.count
        while finished < number { try await Task.sleep(for: .milliseconds(5)) }
    }
}

@MainActor
@Suite(.mainActorLimit, .timeLimit(.minutes(1))) struct BoardModelNoticeTests {
    private let board = TemporaryBoard()
    private let model: BoardModel
    private let timer = NoticeTimer()
    private let notice = Notice(text: "Task moved to the Trash") {}

    init() {
        model = BoardModel(disk: BoardDisk(root: board.root))
        model.notice = notice
    }

    @Test("T07-33 Without VoiceOver a notice goes away after 6 seconds, and not before", arguments: [false, true])
    func noticeWithoutVoiceOver(hasUndo: Bool) async throws {
        let notice = hasUndo ? notice : Notice(text: "The task could not be moved to the Trash.")
        model.notice = nil
        model.notice = notice
        timer.show(notice, in: model, isVoiceOverOn: false)
        try await timer.wait { !timer.waits.isEmpty }
        await timer.settle()
        #expect(timer.waits == [.seconds(6)])
        #expect(model.notice?.id == notice.id)
        try await timer.finishAll()
        #expect(model.notice == nil)
    }

    @Test("T07-33 A notice with Undo stays while VoiceOver is on")
    func noticeWithVoiceOver() async throws {
        timer.show(notice, in: model, isVoiceOverOn: true)
        for _ in 0..<3 { try await timer.finishAll() }
        #expect(model.notice?.id == notice.id)
    }

    @Test("T07-33 A notice without Undo goes away after 6 seconds, also while VoiceOver is on")
    func noticeWithoutUndo() async throws {
        let message = Notice(text: "The task could not be moved to the Trash.")
        model.notice = nil
        model.notice = message
        timer.show(message, in: model, isVoiceOverOn: true)
        try await timer.wait { !timer.waits.isEmpty }
        #expect(timer.waits == [.seconds(6)])
        #expect(model.notice?.id == message.id)
        try await timer.finishAll()
        #expect(model.notice == nil)
    }

    @Test("T07-33 A notice with Undo stays when VoiceOver starts during the 6 seconds")
    func voiceOverStarts() async throws {
        timer.show(notice, in: model, isVoiceOverOn: false)
        try await timer.wait { !timer.waits.isEmpty }
        timer.show(notice, in: model, isVoiceOverOn: true)
        for _ in 0..<3 { try await timer.finishAll() }
        #expect(model.notice?.id == notice.id)
    }

    @Test("T07-33 When VoiceOver stops, the notice goes away after 6 new seconds", arguments: [false, true])
    func voiceOverStops(wasOffBefore: Bool) async throws {
        if wasOffBefore {
            timer.show(notice, in: model, isVoiceOverOn: false)
            try await timer.wait { !timer.waits.isEmpty }
        }
        timer.show(notice, in: model, isVoiceOverOn: true)
        try await timer.finishAll()
        #expect(model.notice?.id == notice.id)

        let count = timer.waits.count
        timer.show(notice, in: model, isVoiceOverOn: false)
        try await timer.wait { timer.waits.count > count }
        await timer.settle()
        #expect(timer.waits.dropFirst(count) == [.seconds(6)])
        #expect(model.notice?.id == notice.id)
        try await timer.finishAll()
        #expect(model.notice == nil)
    }

    @Test("T07-33 The person can close the notice while VoiceOver is on")
    func closeWithVoiceOver() async throws {
        timer.show(notice, in: model, isVoiceOverOn: true)
        await timer.settle()
        model.closeNotice(notice)
        #expect(model.notice == nil)
        try await timer.finishAll()
        #expect(model.notice == nil)
    }

    @Test("T07-33 The close and the end of an old notice do not remove a new notice")
    func oldNoticeDoesNotCloseTheNewOne() async throws {
        timer.show(notice, in: model, isVoiceOverOn: false)
        try await timer.wait { !timer.waits.isEmpty }
        let next = Notice(text: "Task moved to the Trash") {}
        model.notice = next
        try await timer.finishAll()
        #expect(model.notice?.id == next.id)
        model.closeNotice(notice)
        #expect(model.notice?.id == next.id)
    }
}
