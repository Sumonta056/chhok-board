@testable import ChhokBoard
@testable import ChhokBoardKit
import AppKit
import Testing

extension ViewTests {
    @Suite struct CalendarViewTests {
        private func openCalendar() async throws -> Panel {
            let panel = try await Panel(showsBoard: true)
            panel.model.openTask = nil
            panel.state.look = .calendar
            await panel.settle()
            return panel
        }

        @Test("The calendar shows a Task without a Due Date in its row, and the switch goes back to the Board")
        func changeTheView() async throws {
            let panel = try await openCalendar()
            defer { panel.close() }
            #expect(panel.shownTextSet().isSuperset(of: ["No due date", AppPaths.today.monthText(in: .current)]))
            try panel.pressButton("Alpha beta")
            #expect(panel.model.openTask == key)
            try panel.pressButton("Board")
            #expect(panel.state.look == .board)
            await panel.settle()
            #expect(!panel.shownTextSet().contains("No due date"))
        }

        @Test("The button of a day opens a title field for this day, and a different month closes it")
        func addOnADay() async throws {
            let panel = try await openCalendar()
            defer { panel.close() }
            let day = AppPaths.today.firstOfMonth.adding(days: 14)
            try panel.pressButton("Add a task on \(day.shortText(in: .current))")
            #expect(panel.model.quickAdd?.due == day)
            await panel.settle()
            #expect(panel.model.quickAdd?.due == day)
            try panel.pressButton("Next month")
            await panel.settle()
            #expect(panel.model.quickAdd == nil)
        }

        @Test("New Task in the calendar opens the title field in the row without a Due Date")
        func newTask() async throws {
            let panel = try await openCalendar()
            defer { panel.close() }
            panel.state.startQuickAdd(in: panel.model)
            await panel.settle()
            #expect(panel.state.look == .calendar)
            let draft = try #require(panel.model.quickAdd)
            #expect(draft.due == nil)
        }

        @Test("A conflict in the Due Date locks the buttons of both pickers")
        func lockedPickers() async throws {
            let panel = try await Panel()
            defer { panel.close() }
            try await panel.addDueDate()
            #expect(panel.isEnabled("Choose a due date") == [true])
            #expect(panel.isEnabled("Choose a reminder time") == [true])
            try await panel.lock(.dueDate)
            #expect(panel.isEnabled("Choose a due date") == [false])
            #expect(panel.isEnabled("Choose a reminder time") == [false])
        }
    }
}
