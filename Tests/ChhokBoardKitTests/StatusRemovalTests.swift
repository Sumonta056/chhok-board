@testable import ChhokBoardKit
import Testing

private let toDo = StatusID(project: "home", firstName: "To Do", number: 0)
private let done = StatusID(project: "home", firstName: "Done", number: 0)

@Suite struct StatusRemovalTests {
    private func start(_ status: StatusID, _ removal: inout StatusRemoval) -> Bool {
        removal.start(status)
    }

    private func checking() -> StatusRemoval {
        var removal = StatusRemoval()
        let isStarted = start(toDo, &removal)
        #expect(isStarted)
        return removal
    }

    private func asking() -> StatusRemoval {
        var removal = checking()
        removal.finishCheck(asks: true)
        #expect(removal.question == toDo)
        return removal
    }

    @Test("T09-53 At the start there is no question, and a check can start")
    func freeAtTheStart() {
        let removal = StatusRemoval()
        #expect(removal.isFree)
        #expect(removal.question == nil)
        let next = checking()
        #expect(!next.isFree)
        #expect(next.question == nil)
    }

    @Test("T09-53 A second click on the same or a different cross does nothing during the check", arguments: [toDo, done])
    func startDuringTheCheck(_ status: StatusID) {
        var removal = checking()
        for _ in 1...2 {
            let isStarted = start(status, &removal)
            #expect(!isStarted)
            #expect(!removal.isFree)
            #expect(removal.question == nil)
        }
        removal.finishCheck(asks: true)
        #expect(removal.question == toDo)
        #expect(!removal.isFree)
    }

    @Test("T09-53 A second click on the same or a different cross does nothing until the question and its remove end",
          arguments: [toDo, done])
    func startDuringTheQuestion(_ status: StatusID) {
        var removal = asking()
        for _ in 1...2 {
            let isStarted = start(status, &removal)
            #expect(!isStarted)
            #expect(!removal.isFree)
            #expect(removal.question == toDo)
        }
        removal.end()
        #expect(removal.isFree)
        #expect(removal.question == nil)
    }

    @Test("T09-53 A check without a question makes the crosses free", arguments: [toDo, done])
    func checkWithoutAQuestion(_ next: StatusID) {
        var removal = checking()
        removal.finishCheck(asks: false)
        #expect(removal.isFree)
        #expect(removal.question == nil)
        let isStarted = start(next, &removal)
        #expect(isStarted)
        #expect(!removal.isFree)
        removal.finishCheck(asks: true)
        #expect(removal.question == next)
    }

    @Test("T09-53 After Cancel or a remove, the same or a different Status can start", arguments: [toDo, done])
    func startAfterTheEnd(_ next: StatusID) {
        var removal = asking()
        removal.end()
        let isStarted = start(next, &removal)
        #expect(isStarted)
        #expect(!removal.isFree)
        #expect(removal.question == nil)
        removal.finishCheck(asks: true)
        #expect(removal.question == next)
        removal.end()
        #expect(removal.isFree)
        #expect(removal.question == nil)
    }

    @Test("T09-53 The end of a check that does not run changes nothing", arguments: [true, false])
    func finishWithoutACheck(_ asks: Bool) {
        var removal = StatusRemoval()
        removal.finishCheck(asks: asks)
        #expect(removal.isFree)
        #expect(removal.question == nil)

        removal = asking()
        removal.end()
        removal.finishCheck(asks: asks)
        #expect(removal.isFree)
        #expect(removal.question == nil)

        removal = asking()
        removal.finishCheck(asks: asks)
        #expect(!removal.isFree)
        #expect(removal.question == toDo)
    }

    @Test("T09-53 An end without a question changes nothing when no check runs")
    func endWhenFree() {
        var removal = StatusRemoval()
        removal.end()
        #expect(removal.isFree)
        #expect(removal.question == nil)
        let isStarted = start(done, &removal)
        #expect(isStarted)
        removal.finishCheck(asks: true)
        #expect(removal.question == done)
        removal.end()
        removal.end()
        #expect(removal.isFree)
        #expect(removal.question == nil)
    }
}
