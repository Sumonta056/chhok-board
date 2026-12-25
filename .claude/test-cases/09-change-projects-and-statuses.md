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
| T09-19 | auto | Save or rename without a change | No file is written |
| T09-20 | auto | Rename or remove a Status that the Project does not have | No file changes |
| T09-21 | auto | Remove stops at a read-only Task, then remove again | The Status stays until all Tasks have moved, then the work is complete |
| T09-22 | auto | Remove a Status while one Task file is broken | The other Tasks move, and the problem stays visible |
| T09-23 | auto | Status change while `project.md` is broken | An error, and no file changes |
| T09-24 | auto | Change in a Project folder that does not exist | An error, and no folder is made |
| T09-25 | auto | Rename while `project.md` is read-only, then rename again after the repair | An error first, then all files are correct |
| T09-26 | auto | Select a new Linked Repository in the home folder | The file has the short form with `~`, the same as for a new Project |
| T09-27 | auto | Reorder so that a different Status is first, with a Task that has no `status` key | The Task file does not change, and the Task shows in the new first Status |
| T09-28 | auto | Agent changes `project.md` before the person saves a change to a different field | Both changes are in the file |
| T09-29 | auto | Each Status error as text | One clear sentence for each error |
| T09-30 | auto | An error in a Project change, after a part of the change | The file and the board stay as they were |
| T09-31 | auto | A refused rename, remove or Project name, or a Project that does not exist | An error, and the files and the board stay as they were |
| T09-32 | auto | Change, rename and remove one after the other | The board shows each change at once. The page, the open Task and the filter stay |
| T09-33 | auto | Remove a Status with an unsaved edit in one of its Tasks | The edit and the new Status are both saved. A Task that just left the Status does not move |
| T09-34 | auto | Remove a Status while a filter hides some of its Tasks | The hidden Tasks move too |
| T09-35 | auto | A conflict in a different field, just before a rename or remove | The Status changes, and the conflict keeps both versions |
| T09-36 | auto | The person types during a rename or remove | The text and the new Status are both saved, and the board shows the new Status at once |
| T09-37 | auto | A rename or remove stops at a read-only Task, then the same change again | An error first, then the board is correct |
| T09-38 | auto | Number of Tasks in a Status, with a filter, with an unknown Status and with a Task without a `status` key | Exactly the Tasks that a remove moves |
| T09-39 | manual | `Add status` on the board, then type at once | The text goes into the new field, and Escape closes it |
| T09-40 | manual | Change the color of a Status in the settings sheet | The circle, the column and `project.md` have the new color |
| T09-41 | manual | The color menu with VoiceOver | It has a name and a value, and it opens |
| T09-42 | snapshot | `Add status` on the board, with an error | The sentence is complete, in light and dark mode |
| T09-43 | auto | An Agent adds a Task to a Status that is empty on the board, then the person removes this Status | The Status stays, no Task moves, and the app asks with the correct number |
| T09-44 | auto | An Agent changes the name and adds a Status in `project.md` during a rename or remove | The changes of the Agent and the rename or remove are all in the file |
| T09-45 | manual | Type names in three Status fields fast, while the first rename still runs | All three names are saved. A color, close or move change that waits behind a rename applies to the renamed Status |
| T09-46 | auto | A name that only looks empty, or that is equal except for such signs at its ends | Refused, the same as an empty or an equal name |
| T09-47 | manual | `Add status` on the board with an empty name, then Return | One sentence shows, the same as in the settings sheet |
| T09-48 | auto | Move a Task into an empty Status when its file cannot be saved (read-only or broken), then remove this Status | The app asks, because the board shows a Task there. The Status and the move stay |
| T09-49 | auto | An Agent renames or removes a Status while the person types a new name for it in the settings sheet | One sentence shows, the typed name goes away with its row, and the sheet can close |
| T09-50 | manual | Click the crosses of two Statuses with Tasks fast, one after the other | Each question has a target Status that is not the one to remove, and `Remove status` works |
| T09-51 | manual | Type a name in `New status`, press Tab to `Add status`, then Space | The Status is added one time, and no error shows |
| T09-52 | auto | `Done` with U+FE0F, a tag sign, U+2800 or a control character at an end, and a name of only such signs | Refused, the same as an equal or an empty name. An emoji keeps the signs that belong to it |
| T09-53 | manual | Double click the cross of a Status with Tasks, and of an empty Status. Also click a second cross while the first check runs or its question is open | One question or one remove, and no false error. The second cross does nothing |
| T09-54 | manual | A remove fails, because the file of a Task is read-only | The error stays until the next action of the person |
| T09-55 | auto | The file of a Task is broken. The person moves the Task to a different Status, then removes its old Status. Then the file is repaired | The file gets the Status that the person selected, with no conflict |
| T09-56 | auto | An old typed name for a row whose Status is gone, while a different row has that name. Also an empty `Add status` directly after a name was sent | The different Status keeps its name, and no false error shows |
| T09-57 | auto | A Task has an unsaved edit that did not change its Status. An Agent removes its file, and the person renames or removes that Status | The app does not write the file again because of the Status |
| T09-58 | auto | A Task has an unsaved edit. An Agent moves the Task to a different Status, and the person renames or removes the old Status | The Status of the Agent stays, with no conflict in `status`, and the unsaved edit is saved |
| T09-59 | auto | The file of a Task is broken, the person edits its title and renames its Status. Then the file is repaired with the old Status | The file gets the new Status name and the title, with no conflict |
| T09-60 | auto | An Agent renames a Status before the next reload, and the person edits its row. Also a row that the app renamed, when an Agent then gives its old name to a different Status | The edit goes to the correct Status, or an error shows. The different Status does not change. Known limit: when an Agent gives the name of one Status to another Status before one reload, the app cannot know the difference, because the file has only names |
| T09-61 | auto | An Agent moves a Task to a different Status in a broken file. The person moves the same Task to a third Status, not saved, and removes its empty old Status. Then the Agent repairs the file. Also with a correct file when the person moves the Task during the remove, and when the Agent selected the same Status that replaces the removed one | A conflict in `status` shows, and the app does not change the Status in the file until the person selects a version. It can save a different field. No conflict shows when the person and the Agent selected the same Status, and the person then renames or removes it: the file gets the result of this rename or remove |
| T09-62 | auto | The app wrote the new name of a Status in the file of a Task with an unsaved edit. The person then moves the Task, and an Agent writes a different Status or the old name | The write of the Agent is a change of the Agent and not the old state of the app. A conflict in `status` shows |
| T09-63 | auto | The same as T09-61, but the Task has an unsaved edit of a different field, and the person moves it only after the remove. The Agent selected the same Status that replaces the removed one | A conflict in `status` shows |
| T09-64 | auto | The file of a Task is broken. The person moves the Task, removes its old Status and adds a new Status with the same name. Then the file is repaired with this name | A conflict in `status` shows, because the name is now a different Status |
| T09-65 | auto | The file of a Task is broken, and its Status is removed. The Agent repairs the file with the Status that replaces the removed one, or with the removed one, and the person moves the Task during the save | A conflict in `status` for the first value. For the second value the file gets the Status of the person, with no conflict |
| T09-66 | auto | Two removes, one after the other. Also a remove whose target gets a new name after it. The file of the Task is broken during this time, with and without a move of the person | A Status that the Agent selected gives a conflict with a move of the person. Without a move, the file gets the last correct Status |
| T09-67 | auto | A conflict in `status` starts during a save, and the person selects a third Status at that moment | The conflict stays with the last Status of the person, and the Status of the Agent stays in the file |
| T09-68 | auto | The app wrote the new name of a Status, or the target of a remove, in the file of a Task. The person then edits only the title, and an Agent writes the old name again | The old name of the Agent stays in the file, the title is saved, and no conflict shows |
| T09-69 | auto | No Status changes in the Project. The person types more in the title during a save that brings a Status of an Agent, and then moves the Task. Also a move and back before an Agent writes a Status or removes the file, and a new selection during a save when both selected the same Status | No move is lost, no false conflict shows, and the app does not write a removed file again |
| T09-70 | auto | The open Task has a broken file and no unsaved edit. Its Status is renamed or removed, and the person then edits the title or moves the Task. Then the file is repaired with the old Status | The file gets the present Status, or the Status that the person selected, with no conflict |
| T09-71 | auto | Type in a text field of the project settings, then Undo, then leave the field. Also in the search field, the field for a new Task and the name of a new Project | The app and the file have the text that the field shows |
| T09-72 | auto | The question about the Tasks of a Status is open, and an Agent moves the last Task away, or renames or removes the Status | The question closes, and no Status changes |
| T09-73 | auto | The cursor is in the name of the Project in the settings, and an Agent changes this name. Then Undo, with and without earlier typing of the person, and the person leaves the field | Undo does not remove the change of the Agent, and the file keeps the name of the Agent |
| T09-74 | auto | The open Task is the only one in its Status, its file is broken, and it has no unsaved edit. The person removes the Status | The app asks for the new Status, because the Board shows a Task there. After the repair of the file, the Task has the selected Status |
| T09-75 | auto | The icon picker is open, and an Agent removes the Project. Also when it was the only Project, and the person then creates a new one | The picker closes, and it does not open for a different Project |
| T09-76 | auto | A Task is in the Trash, and the person renames or removes its Status. Then `Undo` | The Task comes back and opens. When its Status name does not exist any more, it shows in the first column with the notice of an unknown Status, and its file does not change |
| T09-77 | auto | A Status is renamed or removed while one of its Tasks goes to the Trash. Also when the Trash refuses the Task, and with an unsaved edit | No Task and no edit gets lost, no file comes back by itself, and a refused Task has the new Status name or the selected Status |
| T09-78 | auto | The open Task has a broken file, and its Status is removed. The Task goes to the Trash and comes back with `Undo`. Then the file is repaired | The file gets the selected Status |
| T09-79 | auto | Quit during a rename or a remove of a Status | The app closes only after all files are changed. When the disk does not answer, the app asks. Known limit: when the file of the open Task is broken at quit, the app cannot write the new Status. After the repair, the Task shows with the notice of an unknown Status |
| T09-80 | auto | The project settings are open with a typed name, and the page changes to a different Project, for example with `Undo` of a trash | The name goes to the first Project, and the different Project does not change |
| T09-81 | auto | The only Project goes away while its settings are open. Then the person creates a new Project | The settings close, and they do not open for the new Project |
| T09-82 | auto | The same as T09-78, but a different Task of the column without orders is moved during the trash, or the file is repaired while the trash starts | The file gets the selected Status |
