# Open manual checks

Nobody did these checks by hand with the final code. They are not part of the gate. On 2026-12-26 the person decided to merge tickets 11 and 15 without them and to check them later.

The steps are in `.claude/test-cases/results/11.md` and `.claude/test-cases/results/15.md`. When a check is done, move its row back to the test cases of the ticket and write the result.

**Ticket 15:** No real macOS notification of the final code was seen yet. Do these checks before you depend on Reminders.

| ID | Check | Expected | State |
|---|---|---|---|
| T11-16 | Drop an image and a PDF at the same time | Both are stored | An agent did not drag files from Finder. Do steps 4 and 5 below |
| T11-17 | Click on an image, then Escape | It opens large and closes | Only on the older build of 9060abe, and not again on f26301b: an accessibility press on `drop-bug.png` opened the image large, and an Escape event sent only to that process closed it. Not proved: a real click. Do step 6 below |
| T11-55 | Drag the first item of three with the mouse. An Agent adds an item at the top during the drag. Release below the last item | The dragged item is last, and the item of the Agent stays at the top | An agent did not use the real mouse. The command of step 8 was proved on a temporary board with the app open and no drag: the item came at the top of the file and of the panel after 10 seconds, and the other items stayed. Do step 8 below |
| T15-11 | Reminder with the app closed | It shows | It needs the real notification service. Steps: 11 to 12 |
| T15-12 | Reminder with the app active | It shows | It needs the real notification service. Steps: 4 to 6 |
| T15-13 | Click with the app closed and with the app open | The Task opens | It needs a real click on a notification. Steps: 6 for the open app, 13 for the closed app |
| T15-14 | Click for a Task that was removed | The app opens with a message | It needs a real click on a notification. Steps: 14 to 15 |
| T15-15 | First Due Date | macOS asks one time. No question at the first start | It needs the question of macOS. Steps: 1, 2 and 4 |
| T15-16 | Permission is denied | All other functions work | It needs the permission of macOS. Steps: 2 to 3 |
| T15-17 | Change of the time zone | The plan is correct after the next start | It changes the time zone of the Mac. Steps: 16 to 18 |
| T15-25 | More than 64 Reminders, and the first ones show while the app stays open | The next ones enter the plan | It needs the real notification service. Steps: 19 to 20 |
| T15-26 | Notifications go on in System Settings, and the person comes back | The sentence goes away, and the Reminders are planned | It changes the notification settings. Steps: 4 to 6 |
| T15-27 | Click on a Reminder of a Task in another Project, and while a sheet is open | The correct Project and Task show, and no typed text is lost | It needs a real click on a notification. Steps: 8 and 10 |
| T15-31 | Click on a Reminder while the window is minimized or the app is hidden | The window shows with the Task. To close the window quits the app, and T15-13 covers that state | It needs a real click on a notification. Steps: 7 for the minimized window, 8 for the hidden app. In a temporary copy of commit 3dbd83b with a test probe, in test mode, the code that a click runs brought back a minimized window and a hidden app, both with the correct Task. This was not a real click |
| T15-32 | Change the Due Date, quit at once, and wait for the new time | The notification shows at the new time only | It needs the real notification service. Steps: 11 to 12 |
| T15-40 | Close a Task or move it to the Trash, and quit at once | No old Reminder shows | It needs the real notification service. Steps: 14 for `Done`, 16 for the Trash |
| T15-41 | The Mac sleeps at the time of the Reminder, with the app open | The notification shows after the wake | It needs the real notification service, and the Mac must sleep. Steps: 9 to 10 |

## Ticket 16

On 2026-12-27 the person decided to merge ticket 16 without these checks. The steps are in `.claude/test-cases/results/16.md`. The independent review of the ticket was also skipped, so the save code of 533f811 has no review.

| ID | Check | Expected | State |
|---|---|---|---|
| T16-04 | All snapshots next to the prototype | Each difference has a reason | All other pictures were compared. `icon-picker` shows no picker, because of the snapshot tool. No picture was made after fbdd9e0 |
| T16-05 | Scroll a column with 400 Tasks | No stops | Do steps A |
| T16-06 | A new user starts without a Central Folder | Project, Task, edit, close: without help | Do steps B |
| T16-08 | All work with only the keyboard | Add, move, edit and close | Do steps C |
| T16-09 | All work with VoiceOver | Add, move, edit and close | Do steps D |
| T16-10 | Increase Contrast, Reduce Motion and larger text | All text is readable | Do steps E |
| T16-12 | Requirements R1 to R22 | Each has a test or a manual proof | R7, R16, R17 and R22 have gaps. Do steps G |
| T16-18 | Start the built app with the large board as `APP_ROOT` | The window shows the board in less than two seconds | Corrected in fbdd9e0, and not proved again. Do steps F |
| T16-23 | Click on All Projects with the large board | The sections show in less than one second, and the scrolling has no stops | Do steps H |

These older cases have the result `pass`, but their text says that nobody checked them: T05-17, T05-18, T05-70, T06-15 to T06-19, T06-26, T06-33, T07-12, T07-13, T07-15, T07-27, T09-41 and T09-51.
