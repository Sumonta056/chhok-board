# Test cases for 03: Create projects and tasks

Ticket: [03-create-projects-and-tasks](../../docs/tickets/03-create-projects-and-tasks.md)

| ID | Proof | Case | Expected |
|---|---|---|---|
| T03-01 | auto | Create a Task in a new Project | A valid file that loads as the same Task |
| T03-02 | auto | Title with colon, `#`, quotes, Bangla and a line break | Correct after a restart. The line break becomes a space |
| T03-03 | auto | Title with only spaces | No file |
| T03-04 | auto | Title with 500 characters | The file has the full title |
| T03-05 | auto | New ID is equal to an existing file that does not load | A different ID, and the old file stays |
| T03-06 | auto | Two Tasks at the same moment | Two files |
| T03-07 | auto | New Task in a column with Tasks and in an empty column | First position |
| T03-08 | auto | New Task in a closed Status | Allowed, and the Task is closed |
| T03-09 | auto | Project folder was deleted while the app is open | An error, and no crash |
| T03-10 | auto | Disk is full or the folder has no write permission | An error, and the typed title stays in the field |
| T03-11 | auto | Two Projects with one name | Two different folders |
| T03-12 | auto | Project name `../x`, `.hidden` and only signs | A safe folder inside the Central Folder |
| T03-13 | auto | Linked folder with spaces and in the home folder | Saved with `~` and read correctly |
| T03-14 | auto | New Project | It is open after the creation and has the default Statuses |
| T03-15 | snapshot | New Project sheet and quick add field | Same style as the prototype |
| T03-16 | manual | Command-N on a Board, on All Projects and without a Project | First column, first Project, new Project sheet |
| T03-17 | manual | Escape and Return in the quick add field | Close without a Task, create a Task |
| T03-18 | manual | Shift-Command-N | The new Project sheet opens |
| T03-19 | auto | New ID is equal to an old folder `attachments/<id>` without a Task | A different ID, so that the new Task does not show old Attachments |
| T03-20 | auto | New ID is equal to a folder `<id>.md` or a broken symbolic link `<id>.md` | A different ID, and nothing is written through the link |
| T03-21 | auto | Title with line breaks in a row, at the start or at the end, also U+2028, U+2029 and U+0085 | A row of line breaks becomes one space, and the ends are trimmed |
| T03-22 | auto | Project folder without a `project.md` that loads | An error and no file, because the Task would not show |
| T03-23 | auto | `createTask` with the Project `../x`, an empty text or a symbolic link to a folder outside | An error, and no file outside the Central Folder |
| T03-24 | auto | Status that the Project does not have | An error and no file |
| T03-25 | auto | Order that is `nan` or infinite | An error and no file |
| T03-26 | manual | Disk image without free space | An error, and no partial file stays |
| T03-27 | auto | Project name with spaces at the ends or with line breaks | Saved in one line without spaces at the ends, like a Task title |
| T03-28 | auto | Linked folder with a slash at the end, and an empty text | Saved without the slash, and no `repository` line |
| T03-29 | auto | New Project while another file in the Central Folder cannot be read | The new Project shows and is open, without a second Project after a new try |
| T03-30 | manual | Undo and Redo in the quick add field and in the name field of the sheet, then Return | The saved title is the title that shows |
| T03-31 | manual | Type one character after a failed save | The typed title is not replaced |
| T03-32 | auto | Command-N before the first load ends | Nothing opens, and no Project can be created by mistake from a Task title |
| T03-33 | auto | A file with the new ID appears after the app read the list of IDs | The file stays as it is, and the Task gets a different ID |
| T03-34 | auto | New Project after an earlier load error | All other Projects show again |
| T03-35 | manual | Type a name in the New Project sheet, press Escape, open the sheet again, type a name, then Undo two times and Redo | No exception, and the name comes back |
