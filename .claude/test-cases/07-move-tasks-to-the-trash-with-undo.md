# Test cases for 07: Move tasks to the Trash with undo

Ticket: [07-move-tasks-to-the-trash-with-undo](../../docs/tickets/07-move-tasks-to-the-trash-with-undo.md)

| ID | Proof | Case | Expected |
|---|---|---|---|
| T07-01 | auto | Trash a Task with and without Attachments | All its files are gone from the folder |
| T07-02 | auto | Restore | The board is the same as before |
| T07-03 | auto | Trash with an unsaved edit, then restore | The edit is in the restored file |
| T07-04 | auto | Late save after a trash | The file does not come back |
| T07-05 | auto | Restore when a new file has the same ID | The new file stays, and a message shows |
| T07-06 | auto | Restore when the Trash was emptied | A message, and no crash |
| T07-07 | auto | Restore when the Project folder is gone | A message, and the item stays in the Trash |
| T07-08 | auto | Trash a file that an Agent removed one moment before | No crash, and the card goes away |
| T07-09 | auto | Trash two Tasks, then Undo | The last Task comes back |
| T07-10 | auto | The Trash is not available | An error, and the file stays. The app never deletes it |
| T07-11 | snapshot | Notice with Undo | Same as the prototype |
| T07-12 | manual | Command-Delete in a text field | Text is deleted, not the Task |
| T07-13 | manual | Command-Delete with the focus on a card | The Task goes to the Trash |
| T07-14 | manual | Wait 6 seconds | The notice goes away |
| T07-15 | manual | VoiceOver | The notice is read, and Undo is reachable |
