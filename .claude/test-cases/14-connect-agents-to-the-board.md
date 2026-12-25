# Test cases for 14: Connect agents to the board

Ticket: [14-connect-agents-to-the-board](../../docs/tickets/14-connect-agents-to-the-board.md)

| ID | Proof | Case | Expected |
|---|---|---|---|
| T14-01 | auto | Examples in the guide | They load without a problem |
| T14-02 | auto | Guide text | It has the rules for delete, closed Statuses, IDs and unknown keys |
| T14-03 | auto | Add a note to an empty file, a missing file, and a file without a last line break | The text of the person stays |
| T14-04 | auto | Add a note two times | One note, with the new text |
| T14-05 | auto | Text after the note | It stays |
| T14-06 | auto | Remove the note | The original text |
| T14-07 | auto | Only one marker, or markers in the wrong order | No text of the person is removed |
| T14-08 | auto | Symbolic link | The link stays, and the target changes |
| T14-09 | auto | Link to a missing target | An error, and nothing changes |
| T14-10 | auto | File mode `0600` | The same mode |
| T14-11 | auto | No write permission | An error that the window shows |
| T14-12 | auto | Repository with `CLAUDE.md`, with both files, and with none | The correct files |
| T14-13 | auto | Guide is current | No write |
| T14-14 | auto | Guide was changed by hand | The app writes its version, and git keeps the old one |
| T14-15 | auto | Start of the app | No file for Agent instructions changes |
| T14-16 | snapshot | Agents tab with and without the notes | Path, state and exact text show |
| T14-17 | manual | Add and remove the global note in a test home folder | The files are correct |
| T14-18 | manual | Claude Code in a linked test repository: `What are my tasks?` | It reads the correct Project |
| T14-19 | manual | Claude Code: `Finish the login task` | It does not close the Task |
| T14-20 | auto | Text of the global note and of the repository note, also with a space in the path | Both name the board folder and the guide. The repository note also names the Project folder |
| T14-21 | auto | File without a last line break, and text of the person after the note. Then remove the note | Both texts stay, on separate lines |
| T14-22 | auto | A marker inside a sentence | It is not a marker, and no text is removed |
| T14-23 | auto | Two complete notes in one file | Add leaves one note, and remove leaves none. The other text stays |
| T14-24 | auto | Markers with CRLF line ends or with spaces after them | The app finds the note |
| T14-25 | auto | Install a note when the file and its folder are missing | The file has only the note. Removal leaves no text |
| T14-26 | auto | Spaces or tabs before a marker | It is not a marker, and no text is removed |
| T14-27 | auto | Two start markers and then two end markers, with text of the person between them | The inner note and the marker lines around it go away. All text of the person stays, also after a second removal |
| T14-28 | auto | Note for a Central Folder in the home folder | The path starts with `~`, so that the team does not see the user name |
| T14-29 | auto | Agents tab before and after a click | No file changes before the click. The click changes only its own file |
| T14-30 | auto | Note buttons in a test | All are off |
| T14-31 | auto | Agent file that is not UTF-8 | A readable error, and the file stays |
| T14-32 | auto | The app cannot write the guide: a read-only Central Folder, or `AGENTS.md` is a link or a folder | The board loads, the person sees the reason, and nothing outside the Central Folder changes |
| T14-33 | auto | The folder of the Linked Repository does not exist | The button is off, and the app does not make the folder |
| T14-34 | auto | An editor saves the Agent file between the read and the write of `Add note` or `Remove note` | The text of the editor stays, and the note is added or removed, or an error shows |
| T14-35 | auto | Project settings with eight Statuses, two Agent files, a note error and the question for a remove, in a height of 600 points | The content scrolls, and the buttons at the bottom stay visible |
| T14-36 | manual | Snapshots of the settings window | The real preferences of the app do not change |
| T14-37 | auto | The file has a note with a different text, for example of a different Project | The window says so and offers `Update note`. The click replaces only the note |
| T14-38 | manual | Built app with a window of about 600 points: Project settings with eight Statuses and two Agent files | The sheet stays on the screen and scrolls, and the buttons at the bottom are visible |
| T14-39 | auto | The person moves the focus with Tab and Shift-Tab in long Project settings in a small window | The sheet scrolls, and the field with the cursor always shows |
| T14-40 | auto | `Add note` to a missing file and the first Agent Guide on a disk without an exclusive rename, for example exFAT | The app makes the file, and it does not replace a file that a different app makes at the same time |
| T14-41 | auto | A click on a button with an old state, and a link that changes during the write | The file with the old state does not change and the state is new. Only the new target of the link gets the note |
| T14-42 | auto | State of a file with CRLF, and of a file with two notes | A complete note with CRLF is `Has the note`. Two notes are `Has a different note` |
| T14-43 | auto | The permissions of the file change during the write | The new permissions stay |
| T14-44 | auto | An error in long Project settings in a small window, while the cursor is in a field that is far away: a wrong name, `Closed` for the last open Status, and an error of a note | The error always shows, and also the field with the cursor after Tab. An error of the Project shows in the fixed part above `Done` |
