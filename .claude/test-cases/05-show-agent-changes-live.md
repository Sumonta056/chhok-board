# Test cases for 05: Show agent changes live

Ticket: [05-show-agent-changes-live](../../docs/tickets/05-show-agent-changes-live.md)

| ID | Proof | Case | Expected |
|---|---|---|---|
| T05-01 | auto | Atomic save by a different program | A change is reported |
| T05-02 | auto | New file, removed file and renamed file | Each is reported |
| T05-03 | auto | Many changes in one second | At least one reload after the last change, and not one for each change |
| T05-04 | auto | Change only inside `.git` | No reload |
| T05-05 | auto | The Central Folder is removed and comes back | An error state, then the board again |
| T05-06 | auto | Change arrives during a reload | A second reload runs |
| T05-07 | auto | Half-written file, complete one moment later | The problem goes away without an action |
| T05-08 | auto | Reload with an unsaved edit and a change to a different field | Both are correct after the save |
| T05-09 | auto | The open Task is removed, without an edit | The panel closes with a message |
| T05-10 | auto | The open Task is removed, with an unsaved edit | The panel stays, and the save writes the file |
| T05-11 | auto | Agent renames a Status in `project.md` | The columns change, and Tasks with the old name are marked |
| T05-12 | auto | Agent adds a Project folder | It shows in the sidebar |
| T05-13 | auto | Unknown Status, then flush | The file does not change |
| T05-14 | snapshot | Sidebar with one problem and with three problems | Correct singular and plural text |
| T05-15 | snapshot | Card with an unknown Status | The notice shows the name |
| T05-16 | manual | Type in the Description while an Agent changes the Tags | The cursor stays in its place |
| T05-17 | manual | Show in Finder | The correct file is selected |
| T05-18 | manual | A change with VS Code, with `sed -i` and with Claude Code | Each shows in less than two seconds |
| T05-19 | auto | A change in `.git` and a change to a Task at the same moment | A change is reported |
| T05-20 | auto | A change to `.gitignore`, or in a Project folder with a name such as `site.git` | A change is reported |
| T05-21 | auto | The Central Folder is removed, comes back, and a file changes after that | Each is reported by the same watch |
| T05-22 | auto | Many changes while the reader is busy | One waiting report, not a queue |
| T05-23 | auto | A watch ends while files change, and a second watch is open | No crash, and the second watch still reports |
| T05-24 | auto | The Central Folder is reached through a symbolic link | Changes are reported, and `.git` is still ignored |
| T05-25 | auto | The app saves its own edit | No conflict, no notice and no new save |
| T05-26 | auto | `start` runs again after a failed start | Only one watch is active |
| T05-27 | auto | A change only inside a `.git` folder in a Project folder | No reload |
| T05-28 | auto | The file of the open Task is half-written or broken for a moment | No message about a removed file, and the Task is still open when the file is complete |
| T05-29 | auto | The Central Folder is gone while a Task is open | The error shows. The Task does not close, and there is no message about a removed file |
| T05-30 | auto | The Central Folder is gone while an edit is not saved, then comes back | The edit stays and is saved |
| T05-31 | auto | The open Task has only a changed order, and its file is removed | After the save, the panel does not stay open without a Task |
| T05-32 | auto | An Agent removes the Project folder of the open Task or of the open page | The Task closes with the message, and a different page opens |
| T05-33 | auto | The person adds a Task while a reload runs | The new Task shows and stays open, without a message |
| T05-34 | auto | The model is released | Its watch ends |
| T05-35 | auto | `project.md` of the open page is half-written for a moment while a Task is open | No message about a removed file, and the page and the Task are open when the file is complete |
| T05-36 | auto | `project.md` of the open page is half-written for a moment while the person types a new Task | The page stays, and the typed title stays in the field |
| T05-37 | auto | The file of the open Task, or its `project.md`, is half-written for a moment | The board keeps the last good version of the open Task, so the panel and the cursor stay. The problem shows until the file is complete |
| T05-38 | auto | `project.md` of the open page is half-written for a moment | All cards and the open counts of that Project stay |
| T05-39 | snapshot | The Central Folder is gone while a Board and a Task are open | The error shows, and the Board and the Task stay visible |
| T05-40 | auto | A save failed because the folder was gone or the file was half-written, and then it is good again | The app saves the edit by itself, and the error goes away |
| T05-41 | auto | An Agent removes the Project folder of the open Task, with an unsaved edit | The page, the panel and the text stay, the save error shows, and the app does not make the folder again. When the folder comes back, the edit is saved |
| T05-42 | auto | A Tag filter is on, and the only file with this Tag is half-written for a moment | The filter stays |
| T05-43 | auto | The person types a new Task, and an Agent renames that Status | The field shows in the first Status with the typed title |
| T05-44 | snapshot | On All Projects, `project.md` of the open Task is broken | The panel stays, and the Status does not look like an unknown Status |
| T05-45 | auto | The last Task with the filtered Tag loses it, while a different file has a permanent problem | The filter goes back to all Tags. It stays only while a file or Project that had this Tag is broken |
| T05-46 | auto | The Central Folder moves away while the app runs, and a symbolic link to it comes back in its place | The error goes away, and later changes show live again, also changes through the link path |
| T05-47 | auto | An Agent changes text before, after or around the cursor or the selection of a text that is open | The rule gives the place beside the same text. It is never inside a letter or an emoji |
| T05-48 | manual | The cursor is in the middle of the Description, all edits are saved, and an Agent adds a line at the end or at the start | The new text shows, the cursor stays beside the same text, and the next letters go there |
| T05-49 | auto | The filtered Tag is in a broken file with a different letter case, or the person removes the last filtered Tag while `project.md` is broken | The filter stays in the first case and goes away in the second case |
| T05-50 | auto | A letter of an input method is not finished, for example with a Bangla keyboard, and an Agent changes the same text. Then the letter is finished | The text has the letter and the change of the Agent, and the place after the letter is correct |
| T05-51 | manual | An Agent changes the Description that is open, then Command-Z. Also type, then Command-Z, with no change of an Agent | No crash and no damaged text, and the change of the Agent stays. Undo of typed text is also saved in the file |
| T05-52 | auto | An Agent changes the start and the end of one long paragraph in one save, and the cursor or a selection is in the middle of it | The cursor and the selection stay beside the same text, also with 200 and with 2,000 words in the paragraph |
| T05-53 | manual | A letter of an input method is not finished, an Agent changes the same text, and the person cancels the letter | The change of the Agent shows without another action |
| T05-54 | auto | A word is selected and a letter of an input method over it is not finished. An Agent changes the Description at a different place, or only the Tags. Then the letter is finished | Only the selected word is replaced. The change of the Agent and all other text stay, in the app and in the file |
| T05-55 | manual | The same as T05-54, but the person cancels the letter. Also with no change of an Agent | The view, the app and the file have the same text, without another action. The change of the Agent stays |
| T05-56 | auto | A change of an Agent is in the model but not yet in the text view, and the person types a letter | The text has the letter and the change of the Agent |
| T05-57 | manual | Type in a field, leave the field and come back, with no change of an Agent, then Command-Z | Undo still works |
| T05-58 | auto | An Agent changes the Title and the Description while the focus moves from one field to the other | Each field shows its own text, and the text of one field never goes into the other |
| T05-59 | auto | Paste text with Windows line ends in the Description, leave the field, come back, then Command-Z. Also Undo of the Description while the Title has the focus | Undo works and removes no text that the person did not type |
| T05-60 | auto | A letter of an input method is not finished in the Title or in the Description, and a different Task opens, or the panel closes | The letter is saved in the Task where the person typed it, and the other Task does not change |
| T05-61 | auto | A letter of an input method is not finished in the Description, and the person goes to a different field. Also in the Tags, and a different Task opens or the panel closes | The letter is saved in the Task where the person typed it |
| T05-62 | auto | The window is narrower than 1180 points, and the open panel is scrolled, so that the search field or the field for a new Task is below the panel. The person types there. Also when an Agent changes the open Task at that moment | Only the field with the focus gets the letters. The text of the Task never goes into it, and the file of the Task does not change |
| T05-63 | auto | The same as T05-62, with a letter of an input method that is not finished, then the focus moves or the panel closes | The Title, the Tags and the Description in the file stay the same |
| T05-64 | auto | Quit the app while a letter of an input method is not finished in the Title, the Tags or the Description | The letter is in the file before the app closes |
| T05-65 | auto | The cursor or a selection is in the Title, the Tags or the Description, and an Agent changes text before it. Then Command-Z | The cursor or the selection stays at the same text. Undo does not remove the change of the Agent |
| T05-66 | auto | Tab, Shift-Tab, Return and Escape in the Title, the Tags and the Description, and the names of the fields for Accessibility | The same as before the app used its own text fields |
| T05-67 | snapshot | The panel with a short and a long Title, empty fields with their hint, and the focus in a field, in light and dark | The same as before the app used its own text fields |
| T05-68 | auto | Quit with an unfinished letter while the file cannot be saved, and the person selects `Keep open` | The app asks before it closes, and the letter is still in the field |
| T05-69 | auto | Quit with an unfinished letter in the search field or in the field for a new Task | The app closes, and no Task file changes |
| T05-70 | manual | The keys of T05-66 with `Keyboard navigation` on in macOS | Tab and Shift-Tab reach each part of the panel in the order on the screen, and no text changes |
| T05-71 | auto | The Undo and Redo commands of the Edit menu go to the Title, the Tags and the Description, also after the person leaves the field and comes back | The command undoes only the typing in the field with the focus, and Redo brings it back |
| T05-72 | auto | A different app is in front, and the person clicks one time on the Title or the Tags, then types | The field gets the cursor and the letters, the same as before the app used its own text fields. A field that had the focus before does not change |
| T05-73 | auto | The person types, presses Return or moves the cursor in a long Description until the cursor goes out of the visible part of the panel. Also an Agent changes the Description while the person looks at a different part | The panel scrolls until the cursor shows. A change of an Agent does not scroll the panel |
