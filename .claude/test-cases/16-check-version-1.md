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
