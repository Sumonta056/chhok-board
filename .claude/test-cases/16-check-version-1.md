# Test cases for 16: Check version 1

Ticket: [16-check-version-1](../../docs/tickets/16-check-version-1.md)

| ID | Proof | Case | Expected |
|---|---|---|---|
| T16-01 | auto | 2,000 Tasks | Loading takes less than two seconds |
| T16-02 | auto | Script and app write to one Task 200 times | The file is always valid, and no version is lost |
| T16-03 | auto | All example files: load, save, compare | No difference |
| T16-04 | snapshot | All snapshots next to the prototype | Each difference has a reason |
| T16-05 | manual | Scroll a column with 400 Tasks | No stops |
| T16-06 | manual | A new user starts without a Central Folder | Project, Task, edit, close: without help |
| T16-07 | manual | Claude Code creates and starts a Task with only the guide | A valid file in In Progress |
| T16-08 | manual | All work with only the keyboard | Add, move, edit and close |
| T16-09 | manual | All work with VoiceOver | Add, move, edit and close |
| T16-10 | manual | Increase Contrast, Reduce Motion and larger text | All text is readable |
| T16-11 | manual | Restore an old version with the README | It works |
| T16-12 | manual | Requirements R1 to R22 | Each has a test or a manual proof |
| T16-13 | auto | A script writes the Task between the last check and the write of a save | The version of the script stays, or a conflict shows |
| T16-14 | auto | A script writes the Task between the last check and the write of an answer to a conflict | The version of the script is in the file or in the history |
| T16-15 | auto | A script writes `project.md` between the last check and the write of a project edit | Both changes stay |
| T16-16 | auto | `tools/make-large-board.sh` without a folder, or with a folder that has files | An error, and no file changes |
| T16-17 | auto | The large board from the script | One column has 400 Tasks, for T16-05 |
| T16-18 | manual | Start the built app with the large board as `APP_ROOT` | The window shows the board in less than two seconds |
| T16-19 | auto | One Task changes in a Board with 2,000 Tasks while the app runs | The card changes in less than two seconds |
| T16-20 | auto | A script writes two times during one save, the second time directly after the app replaces the file | The last version of the script is in the file or in a conflict, and no text is mixed |
| T16-21 | auto | A save of a Task file with its own permissions | The permissions are the same as before |
| T16-22 | auto | The app starts with a Board that has Projects | The page is the first Project as soon as the Projects are visible, and never All Projects before that. A page that the person or a Reminder opened during the start stays |
| T16-23 | manual | Click on All Projects with the large board | The sections show in less than one second, and the scrolling has no stops |
