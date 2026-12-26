# Test cases for 11: Add checklists and attachments

Ticket: [11-add-checklists-and-attachments](../../docs/tickets/11-add-checklists-and-attachments.md)

| ID | Proof | Case | Expected |
|---|---|---|---|
| T11-01 | auto | Add, edit, tick, reorder and remove an item | The file is correct each time |
| T11-02 | auto | Item with brackets, colon and Bangla | The same after a restart |
| T11-03 | auto | Empty item | It is not saved |
| T11-04 | auto | Names with spaces, brackets, slashes, only a type, and Bangla | Safe and readable names |
| T11-05 | auto | Equal names, also with different case | Different names |
| T11-06 | auto | File without a type | It is stored and opens in Finder |
| T11-07 | auto | File with 0 bytes and file with 200 MB | Stored, and the window stays responsive |
| T11-08 | auto | Source file disappears during the copy | An error, and no half file |
| T11-09 | auto | Remove an Attachment, then Undo | The list is the same as before |
| T11-10 | auto | Folder dropped from Finder | A message, and nothing is copied |
| T11-11 | auto | Clipboard image as TIFF | Stored as PNG |
| T11-12 | auto | Attachment for a Task that was removed | An error, and no new folder |
| T11-13 | auto | Agent adds a file to the Attachments folder | It shows in the panel |
| T11-14 | snapshot | Checklist with a long item, and 0, 1 and 7 Attachments | Nothing is cut off |
| T11-15 | manual | Paste with Control-Shift-Command-4 | The image is in the panel |
| T11-16 | manual | Drop an image and a PDF at the same time | Both are stored |
| T11-17 | manual | Click on an image, then Escape | It opens large and closes |
| T11-18 | manual | Return and Delete in the checklist | A new item, and an empty item goes away |
| T11-19 | auto | Name longer than 255 characters or bytes, also in Bangla | Shortened, the type stays, and equal long names stay unique |
| T11-20 | auto | Bangla name with a hidden joiner (U+200C or U+200D) | The joiner goes away, and no `-` splits the word |
| T11-21 | auto | Remove an Attachment with an empty name or a name such as `../../project.md` | An error, and nothing moves |
| T11-22 | auto | Remove an Attachment that an Agent already removed | A readable error, and nothing changes |
| T11-23 | auto | The Trash refuses the file | An error, and the file stays |
| T11-24 | auto | Remove `a.png`, add a new `a.png`, then Undo | An error, the new file stays, and the old file stays in the Trash |
| T11-25 | auto | Remove the last Attachment, the `attachments` folder disappears, then Undo | The file comes back |
| T11-26 | auto | The write fails | An error, no half file, and no new empty folder |
| T11-27 | auto | `attachments` or `attachments/<id>` is a link to another folder | An error, and nothing changes outside the Central Folder |
| T11-28 | auto | Name with two types, such as `backup.tar.gz` | `backup-tar.gz` |
| T11-29 | auto | Model: remove an Attachment, then Undo | The list, the notice `Attachment moved to the Trash`, and the list as before |
| T11-30 | auto | Model: store a large file | The main thread stays free during the copy |
| T11-31 | auto | Quit during a copy, a remove or an Undo of an Attachment | The app waits for the end of the work, and the message is correct for an Attachment |
| T11-32 | auto | A reload runs during an attach or a remove | The list on screen is the list on disk |
| T11-33 | auto | Return in an empty last item | No second empty item |
| T11-34 | auto | An empty item in the middle while an Agent changes the checklist | It stays after the same item. When that item is gone, it goes to the end |
| T11-35 | auto | The file already has an empty item | It shows, and it goes away at the next change of the checklist |
| T11-36 | auto | An item with only invisible signs, such as U+200B | It counts as empty |
| T11-37 | auto | An Attachment that can run, such as `run.command` or an app | It shows in Finder and does not start |
| T11-38 | auto | An Attachment with a type that no app knows | It shows in Finder |
| T11-39 | auto | A dropped link or alias | The app stores the target file under the name of the target. A target that is a folder or is missing gives a message |
| T11-40 | auto | An Attachment that can install, start or open something else: `.terminal`, `.workflow`, `.action`, `.mobileconfig`, `.shortcut`, `.prefPane`, `.saver`, `.webloc`, `.inetloc`, `.fileloc` | It shows in Finder and does not open |
| T11-41 | auto | An empty item at the top while an Agent changes the checklist | It stays at the top |
| T11-42 | auto | Add an item when the last item is already empty | The focus goes to the empty item, and there is no second one |
| T11-43 | auto | `Add an item` two times, then a click in the Title, then `Add an item` again | The cursor goes to the empty item each time |
| T11-44 | auto | An Agent changes the text of the item that has the cursor, and the person continues to type | The cursor stays in the item, and no typed letter is lost, as in the Title. When both sides changed the text, a conflict starts, and the cursor leaves the locked item, as in T10-80 |
| T11-45 | auto | Drop with a file and a text on the Description, the Title, the Tags or an item with the cursor | The file goes to the Attachments, and no text changes |
| T11-46 | auto | An Agent puts a link or a Finder alias in the Attachments folder | It shows in Finder and does not open |
| T11-47 | auto | A held Delete key that starts in an empty item | The empty item goes away, and the item before it keeps its text until a new press |
| T11-48 | auto | Attachments with `.mobileprovision`, `.p12`, `.pfx`, `.cer`, `.crt`, `.webbookmark`, `.safariextz`, `.crx`, `.internetconnect`, `.networkconnect` | They show in Finder and do not open |
| T11-49 | auto | An Agent changes the checklist, and the person types, ticks, moves, adds or removes an item before the change shows | Both changes stay, as in T05-56 |
| T11-50 | auto | An Agent removes the item with the cursor while a letter is not finished, for example in Bangla | The letter is not lost without a conflict |
| T11-51 | auto | An Agent adds an item directly before the item with the cursor and also changes the text of that item | The cursor stays in the item with the most similar text |
| T11-52 | auto | Names for VoiceOver after an item is added, moved or removed | `Checklist item 1`, `Checklist item 2` and so on, in the order on screen |
| T11-53 | auto | Name of the check box of an item for VoiceOver | The text of the item, one time |
| T11-54 | auto | An Agent adds an item at the top while the person drags an item | The item goes to the place of the pointer, and the item of the Agent stays |
| T11-55 | manual | Drag the first item of three with the mouse. An Agent adds an item at the top during the drag. Release below the last item | The dragged item is last, and the item of the Agent stays at the top |
| T11-56 | auto | An Agent changes 1 item or all items of a checklist with 500 items while the panel is open | The match of the items runs one time for each change, and its time grows in line with the number of items |
| T11-57 | auto | An Agent removes an item, and before this shows the person types only a space in it, or cancels a letter that is not finished | The screen, the model and the file have the same items, and the removed item does not come back later |
| T11-58 | auto | An Agent replaces an item with a different one, and before this shows the person removes, ticks or moves the old item | The new item of the Agent stays in the file, with its own tick |
| T11-59 | auto | Certificates and keychains, such as `.der`, `.pem`, `.keychain` and `.keychain-db` | They show in Finder and do not open |
| T11-60 | auto | An Agent removes an item and the item before it while the person types in the item | The item stays between the same items as before |
| T11-61 | auto | An Agent removes the item with the cursor, the app keeps it with the typed letters, and then the person erases these letters or uses Undo and types again | The item stays with the new text |
| T11-62 | auto | Paste or drop of a file while a sheet is open | No Attachment is stored |
| T11-63 | auto | An Agent makes two changes of the checklist before the first one shows | The screen, the model and the file have the second change |
