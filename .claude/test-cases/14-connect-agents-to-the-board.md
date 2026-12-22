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
