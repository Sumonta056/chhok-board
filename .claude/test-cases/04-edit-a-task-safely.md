# Test cases for 04: Edit a task safely

Ticket: [04-edit-a-task-safely](../../docs/tickets/04-edit-a-task-safely.md)

| ID | Proof | Case | Expected |
|---|---|---|---|
| T04-01 | auto | Both sides change different fields | Both changes stay |
| T04-02 | auto | Both sides change the same field to different values | A conflict, and the disk value stays |
| T04-03 | auto | Both sides make the same change | No conflict |
| T04-04 | auto | Both sides change the position | No question. The position of the person wins |
| T04-05 | auto | Each field except the position alone in a conflict | The correct field is reported |
| T04-06 | auto | Conflict in two fields and a change in a third | Two fields reported, and the third change is saved |
| T04-07 | auto | Save without a change | The file date does not change |
| T04-08 | auto | Agent changes an unknown key during an edit | The key stays |
| T04-09 | auto | Agent removes the file during an edit | The app writes the file again |
| T04-10 | auto | File becomes broken during an edit | The app does not overwrite it, and the edit stays in memory |
| T04-11 | auto | No write permission | A save error, and the edit stays in memory |
| T04-12 | auto | Save after an error goes away | The edit is saved, and the error goes away |
| T04-13 | auto | Quick edits in a row | One save, with the last value |
| T04-14 | auto | Edit during a save | No letter is lost |
| T04-15 | auto | Agent change arrives during a save | Both changes stay |
| T04-16 | auto | Flush with a fresh edit | The edit is on disk when flush ends |
| T04-17 | auto | Reload with an unsaved edit | The edit stays visible |
| T04-18 | auto | Empty title and title with a line break | The last title stays. The line break becomes a space |
| T04-19 | auto | Tags with spaces, double commas and equal names without case | Clean and unique Tags |
| T04-20 | auto | Set, change and remove the Due Date | The Reminder time starts at 09:00 and goes away with the date |
| T04-21 | auto | Change the Status in the panel | The Task goes to the end of the new column |
| T04-22 | auto | Agent file with Windows line ends, then one edit | The line ends stay |
| T04-23 | snapshot | Panel in light and dark mode, and in a narrow window | Same as the prototype |
| T04-24 | snapshot | Panel with a long title and 12 Tags | Nothing is cut off |
| T04-25 | manual | Click on a different Task while a field has the focus | The text is in the first Task |
| T04-26 | manual | Drag the edge past both limits, then restart | The limits hold, and the width stays |
| T04-27 | manual | Arrow keys on the edge | The width changes by 24 points |
| T04-28 | manual | Quit less than half a second after an edit | The edit is on disk |
| T04-29 | manual | Quit while a save fails | The app asks, and Keep open keeps the text |
| T04-30 | manual | Tab through all fields, and VoiceOver on them | Correct order, and each field has a name |
| T04-31 | auto | The person changes the Due Date, and an Agent changes only the Reminder time | A conflict in the Due Date, and the disk value stays |
| T04-32 | auto | Both sides change different entries of the checklist | A conflict in the checklist, and the disk value stays |
| T04-33 | auto | All eight fields change on both sides | Seven fields reported in the sequence of `TaskField`, and the position of the person wins |
| T04-34 | auto | An Agent changes a field, and the person changes it and then sets it back before the save | No conflict, and the change of the Agent stays |
| T04-35 | auto | Save with an empty title, directly on the disk | An error, and the file does not change |
| T04-36 | auto | Save with a position that is not a finite number | An error, and the file does not change |
| T04-37 | auto | Save without a change, when the file has no Status or has a different header ID | The file date does not change |
| T04-38 | auto | One edit in a Task file that is read-only (mode 0444) | A save error, and the file does not change |
| T04-39 | auto | Description with Windows line ends from the clipboard | The Task after the save is the same as after a reload |
| T04-40 | auto | The Project folder is removed during an edit | A save error, no new folder, and the edit stays in memory |
| T04-41 | auto | A save finds a conflict in a field that the person continues to type in | The disk value stays, and the last text of the person is in the conflict |
| T04-42 | auto | Edits in two Tasks, and the file of one is broken | The other Task is saved |
| T04-43 | auto | A save of one Task succeeds while the edit of another Task still cannot be saved | The save error stays |
| T04-44 | auto | The person types without a pause for more than one second | The text is in the file at least each second |
| T04-45 | auto | Edit of a Task that does not exist | Nothing changes, and no file is made |
| T04-46 | auto | One edit with the default delay and no flush | The edit is in the file in less than one second |
| T04-47 | manual | Type a word and a space in the title, wait one second, then type the next word | The space stays, and the cursor does not move |
| T04-48 | auto | An Agent changes a field, and the person starts to change the same field during the save of a different field | A conflict, the disk value stays, and the text of the person is in the conflict |
| T04-49 | auto | The person adds only a space to the title, an Agent changes the title during that save, and the person continues to type | A conflict, and the file stays |
| T04-50 | auto | Two fields are in conflict while the person types in only one of them | Both fields are in the conflict |
| T04-51 | auto | A second conflict in a different field of the same Task | The conflict has both fields, and the first text stays |
| T04-52 | auto | Unsaved edits after the start, after an edit, after a good save and after a failed save | No, yes, no, yes |
| T04-53 | auto | Select the first Status for a Task with an unknown Status that already shows in the first column | The Status is in the file, and the Task goes to the end of the column |
| T04-54 | auto | Set a Status that the Project does not have | Nothing changes |
| T04-55 | auto | Tags with a line break from the clipboard | The line break becomes a space, and the file can be read |
| T04-56 | auto | A second conflict in the same field of the same Task | One conflict with the last text of the person and the last disk value |
| T04-57 | manual | Remove the Due Date while the Reminder field has the focus | The Reminder field goes away, and no Reminder time stays in the file |
| T04-58 | manual | A second notice comes while the first one shows | The second text shows for its own 6 seconds |
| T04-59 | auto | The person deletes the title letter by letter, and the field stays empty | The title from the start of the edit comes back, also in the file |
| T04-60 | auto | Change the Status to a column that has a Task with an unknown Status, with and without positions | The file of that Task does not change. The moved Task goes after all other Tasks. Only a Task with an unknown Status and no position can show after it |
| T04-61 | auto | One edit in a Description that has a line separator (U+2028) and a form feed | Only the edited text changes. Windows line ends from the clipboard become normal line ends |
| T04-62 | auto | An Agent removes the file, and the save has no change or only a new position | The app does not make the file again |
| T04-63 | auto | An Agent removes the Status line during an edit of a different field | The edit is saved, and the Task gets the first Status of the Project |
| T04-64 | manual | Delete the title with Backspace in the panel, wait one second, then leave the field | The title from the start of the edit shows in the field, on the card and in the file |
| T04-65 | auto | The person removes or changes a Tag that the filter uses, and no other Task has it | The filter stays while the person types. After the save it goes back to all Tags, or takes the new spelling of the Tag |
| T04-66 | auto | The window opens again while the app runs | The page and the open Task stay |
| T04-67 | auto | An Agent removes a file while only a new position is not saved, and the app reloads before the save | After the save the Task is not on the Board |
| T04-68 | auto | The person deletes a title that has two spaces in a row or a line break in the file | The title comes back exactly, and the file does not change |
| T04-69 | manual | Type with a Bangla keyboard in the title and the Description, then select a different Task or quit directly | No letter is lost, and the text is in the first Task |
| T04-70 | auto | The first load fails, the person creates a Project and opens a Task, and then the window opens again | The page and the open Task stay |
| T04-71 | auto | An Agent changes a file, or removes the folder of the open Project, before the window opens again | The Board shows the change. When the Project is gone, the first Project opens |
