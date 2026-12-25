@testable import ChhokBoardKit
import Foundation
import Testing

@Suite struct ReminderPlanTests {
    private let now = "2026-12-22T04:00:00Z"
    private let home = BoardProject(id: "home", name: "Home")

    private func moment(_ text: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: text))
    }

    private func calendar(_ zone: String = "Asia/Dhaka", _ kind: Calendar.Identifier = .gregorian) throws -> Calendar {
        var calendar = Calendar(identifier: kind)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        return calendar
    }

    private func due(_ day: String, _ time: String = "09:00") throws -> Due {
        Due(day: try #require(Day(day)), remind: try #require(ClockTime(time)))
    }

    private func task(_ due: Due?, status: String = "To Do") -> BoardTask {
        task("t1", due, status: status)
    }

    private func task(_ id: String, _ due: Due?, status: String = "To Do", title: String = "Buy milk") -> BoardTask {
        var task = BoardTask(id: id, title: title, status: status)
        task.due = due
        return task
    }

    private func board(_ tasks: BoardTask..., in project: String = "home") -> [TaskKey: BoardTask] {
        Dictionary(uniqueKeysWithValues: tasks.map { (TaskKey(project: project, id: $0.id), $0) })
    }

    private func plan(
        _ tasks: [TaskKey: BoardTask], projects: [BoardProject]? = nil, now: String? = nil, calendar: Calendar? = nil
    ) throws -> [Reminder] {
        ReminderPlan.reminders(
            tasks: tasks, projects: projects ?? [home], now: try moment(now ?? self.now),
            calendar: try calendar ?? self.calendar()
        )
    }

    private func manyTasks(_ count: Int, from first: String) throws -> [(task: BoardTask, date: Date)] {
        let calendar = try calendar()
        let start = try moment(first)
        return try (0..<count).map { index in
            let date = try #require(calendar.date(byAdding: .day, value: index, to: start))
            let due = Due(day: Day(date, calendar: calendar), remind: .morning)
            return (task("t\(index)", due), date)
        }
    }

    @Test("T15-01 A Reminder is at 09:00 or at the time that the person sets, in the local time zone", arguments: [
        ("Asia/Dhaka", "09:00", "2026-12-25T03:00:00Z"),
        ("Asia/Dhaka", "14:30", "2026-12-25T08:30:00Z"),
        ("Asia/Dhaka", "00:00", "2026-12-24T18:00:00Z"),
        ("Asia/Dhaka", "23:59", "2026-12-25T17:59:00Z"),
        ("Europe/Oslo", "09:00", "2026-12-25T08:00:00Z"),
        ("America/Los_Angeles", "14:30", "2026-12-25T22:30:00Z"),
    ])
    func usesTheTime(zone: String, time: String, expected: String) throws {
        let reminders = try plan(board(task(try due("2026-12-25", time))), calendar: calendar(zone))
        #expect(reminders.map(\.date) == [try moment(expected)])
    }

    @Test("T15-01 A Reminder has the Task, its title and the name of its Project")
    func hasTheTexts() throws {
        let work = BoardProject(id: "client-work", name: "Client Work")
        let tasks = board(task("k7m2", try due("2026-12-25"), title: "Send the bill"), in: "client-work")
        let reminder = try #require(try plan(tasks, projects: [home, work]).first)
        #expect(reminder.key == TaskKey(project: "client-work", id: "k7m2"))
        #expect(reminder.title == "Send the bill")
        #expect(reminder.project == "Client Work")
    }

    @Test("T15-01 The Due Date is a Gregorian day, also when the Mac uses another calendar", arguments: [
        Calendar.Identifier.buddhist, .japanese, .islamicUmmAlQura, .persian,
    ])
    func otherCalendars(kind: Calendar.Identifier) throws {
        let reminders = try plan(board(task(try due("2026-12-25", "14:30"))), calendar: calendar("Asia/Dhaka", kind))
        #expect(reminders.map(\.date) == [try moment("2026-12-25T08:30:00Z")])
    }

    @Test("T15-02 A time that is past gives no Reminder", arguments: [
        ("2026-12-22", "09:00"), ("2026-12-22", "09:59"), ("2026-12-21", "23:59"), ("2025-12-25", "14:30"),
    ])
    func skipsPast(day: String, time: String) throws {
        #expect(try plan(board(task(try due(day, time)))).isEmpty)
    }

    @Test("T15-02 A time later today gives a Reminder", arguments: [
        ("10:01", "2026-12-22T04:01:00Z"), ("23:59", "2026-12-22T17:59:00Z"),
    ])
    func keepsLaterToday(time: String, expected: String) throws {
        #expect(try plan(board(task(try due("2026-12-22", time)))).map(\.date) == [try moment(expected)])
    }

    @Test("T15-02 A Reminder of this minute is past when its first second is past")
    func skipsTheStartedMinute() throws {
        #expect(try plan(board(task(try due("2026-12-22", "10:00"))), now: "2026-12-22T04:00:30Z").isEmpty)
    }

    @Test("T15-03 A closed Task and a Task without a Due Date give no Reminder")
    func skipsClosedAndWithoutDate() throws {
        let tasks = board(
            task("closed", try due("2026-12-23"), status: "Done"), task("empty", nil),
            task("open", try due("2026-12-23"), status: "In Progress")
        )
        #expect(try plan(tasks).map(\.key.id) == ["open"])
    }

    @Test("T15-03 The Statuses of the Project of the Task say if the Task is closed")
    func usesTheStatusesOfTheProject() throws {
        let work = BoardProject(id: "work", name: "Work", statuses: [
            BoardStatus(name: "Done", color: .blue, closed: false),
            BoardStatus(name: "Shipped", color: .green, closed: true),
            BoardStatus(name: "Dropped", color: .pink, closed: true),
        ])
        let date = try due("2026-12-23")
        let tasks = board(
            task("a", date, status: "Done"), task("b", date, status: "Shipped"), task("c", date, status: "Dropped"),
            in: "work"
        ).merging(board(task("d", date, status: "Done"))) { first, _ in first }
        #expect(try plan(tasks, projects: [home, work]).map(\.id) == ["work/a"])
    }

    @Test("T15-03 A removed Task gives no Reminder")
    func skipsRemoved() throws {
        var tasks = board(task("a", try due("2026-12-23")), task("b", try due("2026-12-24")))
        #expect(try plan(tasks).map(\.key.id) == ["a", "b"])
        tasks[TaskKey(project: "home", id: "a")] = nil
        #expect(try plan(tasks).map(\.key.id) == ["b"])
        #expect(try plan([:]).isEmpty)
    }

    @Test("T15-04 A Task with a new Due Date or a new time has one Reminder, at the new moment")
    func followsTheNewDate() throws {
        let key = TaskKey(project: "home", id: "t1")
        var tasks = board(task(try due("2026-12-25")))
        let old = try #require(try plan(tasks).first)
        tasks[key]?.due = try due("2026-12-28")
        let moved = try plan(tasks)
        #expect(moved.map(\.date) == [try moment("2026-12-28T03:00:00Z")])
        #expect(moved.map(\.id) == [old.id])
        tasks[key]?.due = try due("2026-12-28", "14:30")
        #expect(try plan(tasks).map(\.date) == [try moment("2026-12-28T08:30:00Z")])
        tasks[key]?.due = try due("2026-12-21")
        #expect(try plan(tasks).isEmpty)
    }

    @Test("T15-05 70 Tasks on 70 days give the nearest 64 Reminders, in order")
    func keepsTheNearest() throws {
        let all = try manyTasks(70, from: "2026-12-23T03:00:00Z")
        let tasks = Dictionary(uniqueKeysWithValues: all.map { (TaskKey(project: "home", id: $0.task.id), $0.task) })
        let reminders = try plan(tasks)
        #expect(reminders.map(\.key.id) == all.prefix(64).map(\.task.id))
        #expect(reminders.map(\.date) == all.prefix(64).map(\.date))
    }

    @Test("T15-05 Past and closed Tasks do not use the places of the nearest 64")
    func countsOnlyUsableTasks() throws {
        let past = try manyTasks(30, from: "2026-11-01T03:00:00Z").map(\.task)
        let future = try manyTasks(64, from: "2026-12-23T03:00:00Z").map(\.task)
        var tasks: [TaskKey: BoardTask] = [:]
        for task in past { tasks[TaskKey(project: "old", id: task.id)] = task }
        for task in future { tasks[TaskKey(project: "home", id: task.id)] = task }
        for var task in future.prefix(20) {
            task.status = "Done"
            tasks[TaskKey(project: "old", id: "closed-\(task.id)")] = task
        }
        let reminders = try plan(tasks, projects: [home, BoardProject(id: "old", name: "Old")])
        #expect(reminders.map(\.id) == future.map { "home/\($0.id)" })
    }

    @Test("T15-05 The nearest Reminders come from all Projects, by day and by time")
    func ordersAllProjects() throws {
        let tasks = board(task("late", try due("2026-12-24", "18:00")), task("next", try due("2026-12-23", "20:00")))
            .merging(board(task("early", try due("2026-12-24", "08:00")), in: "work")) { first, _ in first }
        let projects = [home, BoardProject(id: "work", name: "Work")]
        #expect(try plan(tasks, projects: projects).map(\.id) == ["home/next", "work/early", "home/late"])
        let nearest = ReminderPlan.reminders(
            tasks: tasks, projects: projects, now: try moment(now), calendar: try calendar(), limit: 2
        )
        #expect(nearest.map(\.id) == ["home/next", "work/early"])
    }

    @Test("T15-06 The clock time stays when summer time starts or ends", arguments: [
        ("2027-03-27", "09:00", "2027-03-27T08:00:00Z"),
        ("2027-03-28", "09:00", "2027-03-28T07:00:00Z"),
        ("2027-03-28", "01:30", "2027-03-28T00:30:00Z"),
        ("2027-03-29", "09:00", "2027-03-29T07:00:00Z"),
        ("2027-10-30", "09:00", "2027-10-30T07:00:00Z"),
        ("2027-10-31", "09:00", "2027-10-31T08:00:00Z"),
    ])
    func keepsTheClockTime(day: String, time: String, expected: String) throws {
        let reminders = try plan(board(task(try due(day, time))), calendar: calendar("Europe/Oslo"))
        #expect(reminders.map(\.date) == [try moment(expected)])
    }

    @Test("T15-06 A time that does not exist on the day gives one Reminder directly after the missing hour")
    func missingHour() throws {
        let reminders = try plan(board(task(try due("2027-03-28", "02:30"))), calendar: calendar("Europe/Oslo"))
        let reminder = try #require(reminders.first)
        #expect(reminders.count == 1)
        #expect(try moment("2027-03-28T01:00:00Z")...moment("2027-03-28T01:30:00Z") ~= reminder.date)
    }

    @Test("T15-06 A time that comes two times on the day gives one Reminder with that clock time")
    func repeatedHour() throws {
        let reminders = try plan(board(task(try due("2027-10-31", "02:30"))), calendar: calendar("Europe/Oslo"))
        let reminder = try #require(reminders.first)
        #expect(reminders.count == 1)
        #expect([try moment("2027-10-31T00:30:00Z"), try moment("2027-10-31T01:30:00Z")].contains(reminder.date))
    }

    @Test("T15-07 A Task with an unknown Status is open and gets a Reminder", arguments: ["Waiting", "done", ""])
    func unknownStatusIsOpen(status: String) throws {
        let reminders = try plan(board(task(try due("2026-12-25"), status: status)))
        #expect(reminders.map(\.id) == ["home/t1"])
    }

    @Test("T15-08 The ID of a Reminder is the Project folder and the Task ID, and stays the same")
    func idIsStable() throws {
        let date = try due("2026-12-25")
        let work = BoardProject(id: "client-work", name: "Client Work")
        let tasks = board(task("k7m2", date), in: "client-work")
        #expect(try plan(tasks, projects: [work]).map(\.id) == ["client-work/k7m2"])

        var renamed = work
        renamed.name = "Customers"
        let changed = board(task("k7m2", try due("2026-12-30", "14:30"), title: "Another title"), in: "client-work")
        #expect(try plan(changed, projects: [renamed], now: "2026-12-23T04:00:00Z").map(\.id) == ["client-work/k7m2"])
    }

    @Test("T15-08 Two Projects with the same Task ID have two different Reminder IDs")
    func idsAreDifferentBetweenProjects() throws {
        let date = try due("2026-12-25")
        let tasks = board(task(date)).merging(board(task(date), in: "work")) { first, _ in first }
        let ids = try plan(tasks, projects: [home, BoardProject(id: "work", name: "Work")]).map(\.id)
        #expect(ids.sorted() == ["home/t1", "work/t1"])
    }

    @Test("T15-18 Tasks with the same Reminder time have the order of their IDs, also at the limit of 64")
    func sameTimeIsInOrderOfTheID() throws {
        let date = try due("2026-12-25")
        let ids = (10..<80).map { "t\($0)" }
        for _ in 0..<20 {
            var tasks: [TaskKey: BoardTask] = [:]
            for id in ids.shuffled() { tasks[TaskKey(project: "home", id: id)] = task(id, date) }
            #expect(try plan(tasks).map(\.key.id) == Array(ids.prefix(64)))
        }
    }

    @Test("T15-18 A nearer Reminder comes before a smaller ID")
    func timeComesBeforeTheID() throws {
        let tasks = board(
            task("a", try due("2026-12-26")), task("c", try due("2026-12-25")), task("b", try due("2026-12-25"))
        )
        #expect(try plan(tasks).map(\.key.id) == ["b", "c", "a"])
    }

    @Test("T15-19 A Reminder time that is exactly now gives no Reminder")
    func exactlyNowIsPast() throws {
        #expect(try plan(board(task(try due("2026-12-22", "10:00")))).isEmpty)
    }

    @Test("T15-20 A Task of a Project that is not on the board gives no Reminder, and the other Tasks keep theirs")
    func skipsUnknownProject() throws {
        let date = try due("2026-12-25")
        let tasks = board(task(date)).merging(board(task(date), in: "broken")) { first, _ in first }
        #expect(try plan(tasks).map(\.id) == ["home/t1"])
        #expect(try plan(tasks, projects: []).isEmpty)
    }

    @Test("T15-21 A Task with an unknown Status is open, also when the first Status of the Project is closed")
    func unknownStatusWithClosedFirstStatus() throws {
        let work = BoardProject(id: "work", name: "Work", statuses: [
            BoardStatus(name: "Done", color: .green, closed: true),
            BoardStatus(name: "To Do", color: .blue, closed: false),
        ])
        let date = try due("2026-12-25")
        let tasks = board(task("a", date, status: "Waiting"), task("b", date, status: "Done"), in: "work")
        #expect(try plan(tasks, projects: [work]).map(\.id) == ["work/a"])
    }

    private func changes(
        from pending: [String: Reminder?], to tasks: [TaskKey: BoardTask], projects: [BoardProject]? = nil,
        now: String? = nil, limit: Int = 64, isBroken: (TaskKey) -> Bool = { _ in false }
    ) throws -> (removed: [String], added: [Reminder]) {
        let changes = ReminderPlan.changes(
            from: pending, tasks: tasks, projects: projects ?? [home], now: try moment(now ?? self.now),
            calendar: try calendar(), limit: limit, isBroken: isBroken
        )
        return (changes.removed.sorted(), changes.added)
    }

    private func pending(_ tasks: [TaskKey: BoardTask]) throws -> [String: Reminder?] {
        let reminders = try plan(tasks)
        try #require(reminders.count == tasks.count)
        return Dictionary(uniqueKeysWithValues: reminders.map { ($0.id, $0) })
    }

    @Test("T15-33 With no pending request, each Reminder of the plan is new, the nearest first")
    func firstPlanIsNew() throws {
        let tasks = board(task("a", try due("2026-12-26")), task("b", try due("2026-12-25")))
        let changes = try changes(from: [:], to: tasks)
        #expect(changes.removed.isEmpty)
        #expect(changes.added == (try plan(tasks)))
        #expect(changes.added.map(\.id) == ["home/b", "home/a"])
    }

    @Test("T15-33 A plan that is the same changes no request")
    func samePlanChangesNothing() throws {
        let tasks = board(task("a", try due("2026-12-26")), task("b", try due("2026-12-25")))
        let changes = try changes(from: try pending(tasks), to: tasks)
        #expect(changes.removed.isEmpty)
        #expect(changes.added.isEmpty)
    }

    @Test("T15-33 Only the requests of a closed Task, a removed Task and a Task without a date go away")
    func oldRequestsGoAway() throws {
        let date = try due("2026-12-25")
        let old = board(task("closed", date), task("empty", date), task("open", date), task("removed", date))
        let new = board(task("closed", date, status: "Done"), task("empty", nil), task("open", date))
        let changes = try changes(from: try pending(old), to: new)
        #expect(changes.removed == ["home/closed", "home/empty", "home/removed"])
        #expect(changes.added.isEmpty)
    }

    @Test("T15-33 The requests of a removed Project go away")
    func requestsOfARemovedProject() throws {
        let changes = try changes(from: try pending(board(task(try due("2026-12-25")))), to: [:], projects: [])
        #expect(changes.removed == ["home/t1"])
        #expect(changes.added.isEmpty)
    }

    @Test("T15-33 A new date, a new time, a new title and a new Project name replace only the request of this Task",
          arguments: ["date", "time", "title", "project"])
    func changedRequestIsNew(change: String) throws {
        let date = try due("2026-12-25")
        let other = BoardProject(id: "work", name: "Work")
        let old = board(task(date)).merging(board(task(date), in: "work")) { first, _ in first }
        let requests = Dictionary(uniqueKeysWithValues: try plan(old, projects: [home, other]).map { ($0.id, Reminder?.some($0)) })
        var new = old, project = home
        let key = TaskKey(project: "home", id: "t1")
        switch change {
        case "date": new[key]?.due = try due("2026-12-28")
        case "time": new[key]?.due = try due("2026-12-25", "14:30")
        case "title": new[key]?.title = "Buy bread"
        default: project.name = "House"
        }
        let changes = try changes(from: requests, to: new, projects: [project, other])
        #expect(changes.added == (try plan(new, projects: [project, other]).filter { $0.id == "home/t1" }))
        #expect(changes.added.count == 1)
        #expect(changes.removed.allSatisfy { $0 == "home/t1" })
    }

    @Test("T15-33 A request with an unknown ID or without a readable date goes away, and a Task of the plan gets a new one")
    func unreadableRequests() throws {
        let tasks = board(task(try due("2026-12-25")))
        let changes = try changes(from: ["old-id": nil, "home/gone": nil, "home/t1": nil], to: tasks)
        #expect(changes.removed.filter { $0 != "home/t1" } == ["home/gone", "old-id"])
        #expect(changes.added == (try plan(tasks)))
    }

    @Test("T15-33 A request whose time passed stays while its Task still has this time", arguments: [
        "2026-12-25T03:00:00Z", "2026-12-25T03:00:30Z", "2026-12-25T03:01:01Z", "2026-12-25T12:00:00Z", "2026-12-28T03:00:00Z",
    ])
    func passedRequestStays(now: String) throws {
        let tasks = board(task(try due("2026-12-25")))
        let changes = try changes(from: try pending(tasks), to: tasks, now: now)
        #expect(changes.removed.isEmpty)
        #expect(changes.added.isEmpty)
    }

    @Test("T15-33 A request whose time passed goes away when its Task is closed or removed, or has a new date", arguments: [
        "closed", "removed", "no date", "later", "earlier",
    ], ["2026-12-25T03:00:30Z", "2026-12-25T12:00:00Z"])
    func passedRequestGoesAway(change: String, now: String) throws {
        let old = board(task(try due("2026-12-25")))
        let new = switch change {
        case "closed": board(task(try due("2026-12-25"), status: "Done"))
        case "removed": [TaskKey: BoardTask]()
        case "no date": board(task(nil))
        case "later": board(task(try due("2026-12-28")))
        default: board(task(try due("2026-12-24")))
        }
        let changes = try changes(from: try pending(old), to: new, now: now)
        if change == "later" {
            #expect(changes.added.map(\.date) == [try moment("2026-12-28T03:00:00Z")])
        } else {
            #expect(changes.removed == ["home/t1"])
            #expect(changes.added.isEmpty)
        }
    }

    @Test("T15-33 A Task whose time passed without a request gets no late request")
    func noLateRequest() throws {
        let changes = try changes(from: [:], to: board(task(try due("2026-12-21"))))
        #expect(changes.removed.isEmpty)
        #expect(changes.added.isEmpty)
    }

    @Test("T15-33 A nearer Reminder at the limit takes the place of the last pending request")
    func nearerReminderAtTheLimit() throws {
        let old = board(task("a", try due("2026-12-26")), task("b", try due("2026-12-27")))
        let new = old.merging(board(task("near", try due("2026-12-25")))) { first, _ in first }
        let changes = try changes(from: try pending(old), to: new, limit: 2)
        #expect(changes.removed == ["home/b"])
        #expect(changes.added.map(\.id) == ["home/near"])
    }

    @Test("T15-36 The request of a broken Task stays, and the request of a removed Task goes away")
    func brokenTaskKeepsItsRequest() throws {
        let date = try due("2026-12-25")
        let old = board(task("broken", date), task("good", date), task("removed", date))
        let new = board(task("good", try due("2026-12-26")))
        let changes = try changes(from: try pending(old), to: new, isBroken: { $0.id == "broken" })
        #expect(changes.removed.filter { $0 != "home/good" } == ["home/removed"])
        #expect(changes.added == (try plan(new)))
    }

    @Test("T15-42 A request whose time passed stays with its old title, because the time decides", arguments: [
        "2026-12-25T03:00:30Z", "2026-12-25T12:00:00Z",
    ])
    func passedRequestStaysWithItsOldTitle(now: String) throws {
        let date = try due("2026-12-25")
        let requests = try pending(board(task("t1", date)))
        var project = home
        project.name = "House"
        let changes = try changes(from: requests, to: board(task("t1", date, title: "Buy bread")), projects: [project], now: now)
        #expect(changes.removed.isEmpty)
        #expect(changes.added.isEmpty)
    }

    private func after(_ changes: (removed: [String], added: [Reminder]), _ pending: [String: Reminder?]) -> [String: Reminder?] {
        let added = Dictionary(uniqueKeysWithValues: changes.added.map { ($0.id, Reminder?.some($0)) })
        return pending.filter { !changes.removed.contains($0.key) }.merging(added) { _, new in new }
    }

    @Test("T15-44 Pending Reminders of broken Tasks and 64 planned ones give the nearest 64", arguments: [false, true])
    func brokenTasksAtTheLimit(isPlanPending: Bool) throws {
        let good = Dictionary(uniqueKeysWithValues: try manyTasks(64, from: "2026-12-26T03:00:00Z").map {
            (TaskKey(project: "home", id: $0.task.id), $0.task)
        })
        let broken = board(
            task("broken-near", try due("2026-12-25")), task("broken-middle", try due("2027-01-10", "14:30")),
            task("broken-far", try due("2027-12-25"))
        )
        let requests = try pending(broken).merging(isPlanPending ? try pending(good) : [:]) { first, _ in first }
        let expected = try plan(good.merging(broken) { first, _ in first })
        try #require(expected.count == 64)
        let changes = try changes(from: requests, to: good, isBroken: { $0.id.hasPrefix("broken") })
        let result = after(changes, requests)
        #expect(result.keys.sorted() == expected.map(\.id).sorted())
        #expect(result["home/broken-near"] != nil && result["home/broken-middle"] != nil)
        #expect(result["home/broken-far"] == nil && result["home/t62"] == nil && result["home/t63"] == nil)
        let next = try self.changes(from: result, to: good, isBroken: { $0.id.hasPrefix("broken") })
        #expect(next.removed.isEmpty && next.added.isEmpty, "The same plan changes the requests again")
    }

    @Test("T15-44 With the same time at the limit, the ID decides also between a broken Task and a planned one", arguments: [
        ("a", ["home/a", "home/b"]), ("c", ["home/b", "home/c"]), ("e", ["home/b", "home/d"]),
    ])
    func sameTimeWithABrokenTask(broken: String, expected: [String]) throws {
        let date = try due("2026-12-25")
        let requests = try pending(board(task(broken, date)))
        let good = board(task("b", date), task("d", date))
        let changes = try changes(from: requests, to: good, limit: 2, isBroken: { $0.id == broken })
        #expect(after(changes, requests).keys.sorted() == expected)
    }

    @Test("T15-44 A broken Task that still shows on the board uses one place, and one without a pending Reminder uses none")
    func brokenTaskUsesOnePlace() throws {
        let tasks = board(task("a", try due("2026-12-25")), task("b", try due("2026-12-26")))
        let requests = try pending(tasks)
        let shown = try changes(from: requests, to: tasks, limit: 2, isBroken: { $0.id == "a" })
        #expect(shown.removed.isEmpty && shown.added.isEmpty)
        let noRequest = try changes(from: [:], to: tasks, limit: 2, isBroken: { $0.id == "c" })
        #expect(noRequest.added.map(\.id) == ["home/a", "home/b"])
    }
}
