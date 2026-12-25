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
| T07-16 | auto | Two Tasks with the same ID in two Projects are in the Trash, then restore | Each goes back to its own Project |
| T07-17 | auto | The Trash takes the Task file but not the Attachments | An error, and both stay in the folder |
| T07-18 | auto | The `attachments` folder was removed before Undo, and the Project folder still exists | The app makes the folder again and restores all files |
| T07-19 | auto | At Undo, a new `attachments/<id>` folder exists without a new Task file | Nothing is overwritten or half restored, and a message shows |
| T07-20 | auto | Only the Attachments were removed from the Trash, then restore | A message, and the Task file stays in the Trash |
| T07-21 | auto | An Agent removed the Task file, but `attachments/<id>` still exists | No crash, the card goes away, and the Attachments stay in the folder |
| T07-22 | auto | The names on disk have a different letter case | All files go to the Trash and come back with the same names |
| T07-23 | auto | Undo two times for the same Task, one after the other and at the same time | The Task comes back one time, and no false error shows |
| T07-24 | auto | Move the same Task to the Trash two times, one after the other and at the same time | One item in the Trash, one notice with Undo, and no false error |
| T07-25 | auto | The Tag filter is on, and the last Task with this Tag goes to the Trash | The filter goes back to all Tags, the same as in T04-65 |
| T07-26 | auto | The unsaved edit of the Task cannot be saved, and the person moves the Task to the Trash | Nothing goes to the Trash. The Task stays open with its edit, and a message shows |
| T07-27 | manual | Open the New Project window and close it with Cancel, with Escape and after a new Project. Then open a Task and press Command-Delete | The Task goes to the Trash, and `Move to Trash` is on in the menu |
| T07-28 | manual | Quit the app while a Task with an Attachment goes to the Trash | The app finishes the move before it closes. The file and the Attachments are at the same place |
| T07-29 | auto | `project.md` was removed before Undo, and the Project folder still exists | The files go back to the folder, and a message says that the file is back but the Project cannot be read |
| T07-30 | auto | Undo of a Task that the filter hides, a trash that fails after an Agent changed the board, and a failed trash where a file cannot go back to the folder | The filter is cleared, the board shows the files on the disk, and the message says that the file is in the Trash |
| T07-31 | auto | Quit the app while Undo brings back a Task with an Attachment | The app has unfinished work until the file and the Attachments are both back |
| T07-32 | auto | The move back fails after a failed trash, and the Task was open | The panel closes, because the Task is not on the Board, and the message stays |
| T07-33 | auto | The notice with `Undo` shows while VoiceOver is on. Also VoiceOver starts or stops while the notice shows, and a second Task goes to the Trash | The notice stays while VoiceOver is on, until the person closes it, selects `Undo` or moves a different Task. When VoiceOver stops, the notice goes away after 6 seconds. Without VoiceOver nothing changes |
| T07-34 | auto | A Task is open in the panel. The person moves a different card with Option and an arrow key, also to a different column, and presses Command-Delete | The moved card with the focus goes to the Trash, and the open Task stays |
| T07-35 | auto | The person moves a Task that is on its way to the Trash. Also its card goes to the Trash during a drag | Nothing changes for the other Tasks, their order stays, and no landing line stays |
| T07-36 | auto | A letter of an input method is not finished in the Title, the Tags or the Description, and the Task goes to the Trash. Then Undo | The letter is in the file in the Trash and in the Task after Undo |
| T07-37 | auto | The person types while the Task goes to the Trash, and the Trash refuses it. Also quit with an unfinished letter during a trash | The field, the app and the file have the same text, and the person can type again. The app finishes the move and keeps the letter |
| T07-38 | auto | An Agent removes the file during the trash of a Task with an unsaved move | Only the message `The file of the task was already removed` shows |
| T07-39 | auto | The notice with `Undo` shows, and an Agent removes the file of a different, open Task. Also a second trash fails while the notice shows, with and without VoiceOver | The notice with `Undo` stays for its full time. The other message shows after it. A message without `Undo` never replaces a notice with `Undo` |
| T07-40 | auto | The file of the open Task is half-written. The Task goes to the Trash, then Undo | The file is back. The Task opens again as before, or a message says that the file is back but the Task cannot be read |
| T07-41 | auto | A trash fails because the Project folder is gone, or because a file cannot go back. Also the case of T07-38 with a failed save and more than one reload | Only one message shows, and it is the exact one |
| T07-42 | auto | The Trash refuses a Task. During the trash, a different Task of a column without orders was moved, or an Agent added an Attachment | The Task has its old place and shows the new Attachment |
| T07-43 | auto | A message about a Task waits behind a notice with `Undo`, and the same Task then goes to the Trash or comes back | The old message about this Task does not show any more. A waiting message about a different Task still shows |
| T07-44 | auto | A different Task is moved in a column without orders during a trash. The trash fails, and the file cannot go back. Also when the Project folder goes away directly after a trash | The panel closes at once, only the exact message shows, and no save error stays for a Task that is in the Trash |
| T07-45 | auto | A message that the file of an open Task was removed waits, and a different Task is open when it shows | The message has the title of the removed Task |
| T07-46 | auto | The file of a Task that is not open becomes half-written directly before the trash. Then Undo | The file is back, and the Task opens or a message says that the Task cannot be read |
