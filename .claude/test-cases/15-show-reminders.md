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
