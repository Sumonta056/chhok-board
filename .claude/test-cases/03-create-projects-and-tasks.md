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
