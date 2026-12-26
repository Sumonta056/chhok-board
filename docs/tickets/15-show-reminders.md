# 15: Show reminders

**What to build:** The person gets a macOS notification for the Due Date of an open Task. A click opens the Task.

**Blocked by:** 02: Test macOS notifications, 04: Edit a task safely

**Status:** review

**Test cases:** [15-show-reminders](../../.claude/test-cases/15-show-reminders.md)

**Rules:** [CLAUDE.md](../../CLAUDE.md), [PLAN.md](../PLAN.md), [DESIGN.md](../DESIGN.md)

## Done when

- [ ] A Reminder shows at 09:00 on the Due Date, or at the time that the person sets
- [ ] It also shows while the app is closed
- [ ] A click opens the app on the correct Task
- [ ] A Task that is closed, deleted or has a new date gives no old Reminder
- [ ] A past time gives no notification
- [ ] With more than 64 Reminders, the nearest ones are planned first
- [ ] The app asks for permission only at the first Due Date
- [ ] When notifications are off, the app says so and opens System Settings on request

## Stages

Build the stages in order. In each stage the tester commits failing tests first, and the builder then makes them pass. Add the test case IDs to the names of the example tests.

### Stage 1: Reminders

**Files:**
- Create: `Sources/ChhokBoardKit/Reminders/ReminderPlan.swift`, `Sources/ChhokBoard/ReminderService.swift`
- Modify: `Sources/ChhokBoard/ChhokBoardApp.swift`, `Sources/ChhokBoard/Views/PropertyGrid.swift`
- Test: `Tests/ChhokBoardKitTests/ReminderPlanTests.swift`

**Interfaces:**
- Consumes: `BoardModel.tasks`, `BoardModel.projects`
- Produces:

```swift
public struct Reminder: Equatable, Sendable { public let key: TaskKey; public let title: String; public let project: String; public let date: Date; public var id: String { get } }
public enum ReminderPlan {
    public static func reminders(tasks: [TaskKey: BoardTask], projects: [BoardProject], now: Date, calendar: Calendar, limit: Int = 64) -> [Reminder]
}
```

- Read `.claude/test-cases/results/02.md` first. Stop when ticket 02 failed and the person has not decided.
- **Write the failing tests.** Use the time zone `Asia/Dhaka` and `now` = 2026-12-22 10:00.
  - `skipsPastAndClosed`: an open Task for today at 09:00 and a closed Task for tomorrow give no Reminder.
  - `usesTheTime`: a Task for 2026-12-25 with 14:30 gives 2026-12-25 14:30 in Dhaka.
  - `keepsTheNearest`: 70 Tasks on 70 different days give 64 Reminders, and the first is the nearest day.
  - `idIsStable`: the `id` is `<project>/<task id>`.
- **Run `swift test --filter ReminderPlanTests`.** Expected: FAIL. Implement. Expected: PASS.
- **Build `ReminderService`** with `UNUserNotificationCenter`. After each change of the model, wait 1 second and replace all pending requests with the plan. Use a calendar trigger. The title is the Task title, and the body is the Project name. A click opens the app on that Task. Show notifications also when the app is active.
- **Ask for permission only when the person sets the first Due Date.** When notifications are off, show `Reminders are off in System Settings` below the Reminder field, with a button that opens System Settings.
- **Do not start the service when `AppPaths.isTest` is true.**
- **Test by hand.** Set a Reminder 2 minutes ahead, close the app, and wait. Expected: the notification shows, and a click opens the Task.
