# Test cases for 15: Show reminders

Ticket: [15-show-reminders](../../docs/tickets/15-show-reminders.md)

| ID | Proof | Case | Expected |
|---|---|---|---|
| T15-01 | auto | Reminder at 09:00 and at 14:30 | The correct moment in the local time zone |
| T15-02 | auto | Past time today | No Reminder |
| T15-03 | auto | Closed Task, removed Task, and Task without a date | No Reminder |
| T15-04 | auto | New date for a Task | One Reminder, with the new date |
| T15-05 | auto | 70 Tasks | The nearest 64, in order |
| T15-06 | auto | Change to summer time | The clock time stays, also for a time that does not exist on that day |
| T15-07 | auto | Task with an unknown Status | It is open and gets a Reminder |
| T15-08 | auto | Stable ID | The same after a restart |
| T15-09 | auto | Test mode | No contact with the notification service |
| T15-10 | snapshot | Field with notifications off | The sentence and the button show |
| T15-11 | manual | Reminder with the app closed | It shows |
| T15-12 | manual | Reminder with the app active | It shows |
| T15-13 | manual | Click with the app closed and with the app open | The Task opens |
| T15-14 | manual | Click for a Task that was removed | The app opens with a message |
| T15-15 | manual | First Due Date | macOS asks one time. No question at the first start |
| T15-16 | manual | Permission is denied | All other functions work |
| T15-17 | manual | Change of the time zone | The plan is correct after the next start |
| T15-18 | auto | Tasks with the same Reminder time at the limit of 64 | The order and the choice are the same each time, by ID |
| T15-19 | auto | The Reminder time is exactly now | No Reminder |
| T15-20 | auto | The Project of the Task is not on the board | No Reminder and no crash |
| T15-21 | auto | Unknown Status, and the first Status of the Project is closed | The Task is open and gets a Reminder, as in T15-07 |
| T15-22 | auto | Many changes in one second | One new plan, with the last state |
| T15-23 | auto | The board is not loaded yet, or it cannot load | The pending Reminders stay |
| T15-24 | auto | An Agent sets the first Due Date | No question for permission |
| T15-25 | manual | More than 64 Reminders, and the first ones show while the app stays open | The next ones enter the plan |
| T15-26 | manual | Notifications go on in System Settings, and the person comes back | The sentence goes away, and the Reminders are planned |
| T15-27 | manual | Click on a Reminder of a Task in another Project, and while a sheet is open | The correct Project and Task show, and no typed text is lost |
| T15-28 | auto | macOS never asked, an Agent set the Due Date, and the person changes the date or the Reminder time | macOS asks one time |
| T15-29 | auto | The person closes or removes a Task and quits at once | The plan is current before the app ends, so no old Reminder shows |
| T15-30 | auto | Click on a Reminder of a Task with a broken file | The app opens with `The task of this reminder cannot be read` |
| T15-31 | manual | Click on a Reminder while the window is minimized or the app is hidden | The window shows with the Task. To close the window quits the app, and T15-13 covers that state |
| T15-32 | manual | Change the Due Date, quit at once, and wait for the new time | The notification shows at the new time only |
| T15-33 | auto | Difference between the pending requests and the plan: removed or closed Task, new date, new title, unknown ID | Only the necessary requests go away or are new. A pending request stays when its time passed and its Task still has this time |
| T15-34 | auto | Request for macOS, also on days with a change to summer time | The next date of its trigger is the date of the Reminder. Title, Project and ID are correct |
| T15-35 | auto | A Reminder shows while the app stays open and nothing changes | A new plan follows |
| T15-36 | auto | A Task file or `project.md` gets broken while Reminders are pending | The Reminders of the broken Tasks stay on each page |
| T15-37 | auto | The person types while the quit waits for the notification service | The text is saved, and no false message shows |
| T15-38 | auto | The notification service does not answer one time | Later plans still work |
| T15-39 | auto | Two clicks on Reminders of different Projects while a new Task has typed text | The text stays |
| T15-40 | manual | Close a Task or move it to the Trash, and quit at once | No old Reminder shows |
| T15-41 | manual | The Mac sleeps at the time of the Reminder, with the app open | The notification shows after the wake |
| T15-42 | auto | The title changes after the time of a pending Reminder passed | The pending request stays, because its Task still has this time |
| T15-43 | auto | The person changes a Due Date or closes a Task while the quit waits for the notification service | The last plan has this change |
| T15-44 | auto | Pending Reminders of broken Tasks together with 64 planned Reminders | At most 64 requests, the nearest first |
| T15-45 | auto | A click on a Reminder opens a different Project, a second click comes back at once, and then the person leaves the page | The new Task closes as usual |
| T15-46 | auto | The notification service gives no answer, and nothing changes after that | A new plan follows after 60 seconds, and only one in each 60 seconds |
| T15-47 | auto | The answer to a change comes after the time limit | A new plan follows, and the pending requests are correct |
| T15-48 | auto | A letter is not finished, for example in Bangla, while the quit waits for the notification service | The letter is saved |
| T15-49 | auto | The person allows notifications in the system settings while the app is open | A new plan follows without a change on the board |
