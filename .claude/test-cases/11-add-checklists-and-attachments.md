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
