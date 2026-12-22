# Test cases for 09: Change projects and statuses

Ticket: [09-change-projects-and-statuses](../../docs/tickets/09-change-projects-and-statuses.md)

| ID | Proof | Case | Expected |
|---|---|---|---|
| T09-01 | auto | Rename a Status with Tasks | All files have the new name |
| T09-02 | auto | Rename only the case of a name | Allowed |
| T09-03 | auto | Rename to an existing name | An error, and no file changes |
| T09-04 | auto | Rename with an unsaved edit | The edit and the new name are both saved |
| T09-05 | auto | Stop after half of the Task files, then rename again | All files are correct |
| T09-06 | auto | Rename while one Task file is broken | The other files change, and the problem stays visible |
| T09-07 | auto | Remove a Status with Tasks | The Tasks move to the selected Status |
| T09-08 | auto | Remove a Status without Tasks | No other file changes |
| T09-09 | auto | Remove or reopen the last closed Status | An error |
| T09-10 | auto | Reorder Statuses | The new order is on disk, and Tasks do not change |
| T09-11 | auto | Add six and then seven Statuses | Different colors for six, then a repeated color |
| T09-12 | auto | Change the name of the Project | The folder name stays |
| T09-13 | auto | Remove the Linked Repository | The key goes away |
| T09-14 | auto | Unknown keys in `project.md` | They stay |
| T09-15 | snapshot | Settings sheet, icon picker and each error sentence | Clear, and nothing is cut off |
| T09-16 | manual | Select an icon by keyboard | Arrow keys and Return work |
| T09-17 | manual | The Linked Repository folder no longer exists | The sheet shows it, and the person can select a new one |
| T09-18 | manual | Remove a Status with three Tasks | The question has the correct number |
