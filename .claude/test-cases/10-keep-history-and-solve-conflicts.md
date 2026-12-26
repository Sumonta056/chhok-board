# Test cases for 10: Keep history and solve conflicts

Ticket: [10-keep-history-and-solve-conflicts](../../docs/tickets/10-keep-history-and-solve-conflicts.md)

| ID | Proof | Case | Expected |
|---|---|---|---|
| T10-01 | auto | First commit in a new folder | A repository with one commit |
| T10-02 | auto | No change | No commit |
| T10-03 | auto | Commit signing and hooks in the git settings | The commit works |
| T10-04 | auto | A parent folder is a repository | The Central Folder has its own history |
| T10-05 | auto | File names with spaces, Bangla and quotes | They are in the commit |
| T10-06 | auto | A version that is not on disk | It is in the history, and the file does not change |
| T10-07 | auto | `index.lock` exists | An error, and the next commit works after its removal |
| T10-08 | auto | git is not installed or returns an error | A notice one time, and saves still work |
| T10-09 | auto | Output larger than 64 KB | The app does not wait forever |
| T10-10 | auto | Many edits in 5 seconds | One commit |
| T10-11 | auto | Conflict starts | Both versions are in the history |
| T10-12 | auto | Select my version | My text is on disk |
| T10-13 | auto | Select the version on disk | No file changes |
| T10-14 | auto | Conflict in two fields with different choices | Each field has the selected value |
| T10-15 | auto | Agent changes a third field during the question | The change stays |
| T10-16 | auto | Agent changes the conflict field again during the question | No text is lost. The history has all versions |
| T10-17 | auto | The file is removed during the question | The selected version is written |
| T10-18 | auto | App restarts during a conflict | The version of the person is in the history |
| T10-19 | snapshot | Banner, card notice and question with one and with two fields | Same as the prototype |
| T10-20 | manual | Edit a different field during a conflict | It works, and the conflict field is locked |
| T10-21 | manual | Escape in the question | The question closes, and the conflict stays |
| T10-22 | auto | Agent writes a different field between the read and the write of a save | Both changes are in the file |
| T10-23 | auto | Agent writes the same field between the read and the write of a save | A conflict shows, and no text is lost |
| T10-24 | auto | The person and an Agent both move a Task to the new name of a renamed Status | No conflict, and the Task has the new name |
| T10-25 | auto | Rename of a Status stops halfway | An error, no Task is lost, and a second rename completes the work |
| T10-26 | auto | Remove a Status that has a Task without the key `status` | The file has the Status that the person selected |
| T10-27 | auto | Conflict in `status`, then a rename of that Status | The conflict shows the new name |
| T10-28 | auto | Agent repairs a broken file with a new title while the trash starts and breaks it again, and the order changes during the trash. Then Undo and a repair | The title of the Agent stays |
| T10-29 | auto | The order of a broken Task changes during the trash, then Undo and a repair | The new order is saved |
| T10-30 | auto | Agent writes a Task file between the read and the write of a rename or a remove of a Status | Its change stays |
| T10-31 | auto | Agent changes `project.md` between the read and the write of a project edit | Both changes stay |
| T10-32 | auto | Agent writes a broken file between the read and the write of a save | An error, the text of the Agent stays, and the app keeps the edit |
| T10-33 | auto | Agent removes the file between the read and the write of a save | The app writes the file again, as in D19. A change of only the order does not write it |
| T10-34 | auto | Rename of a Status stops halfway, and the person moves a Task during it | No conflict with the name that the app wrote |
| T10-35 | auto | Conflict in `status`, then a remove of the Status on one side | The conflict shows the Status that the person selected. It ends when both sides are equal |
| T10-36 | auto | Task with a conflict in `status` goes to the Trash, a rename of the Status, then Undo | The conflict shows the new name |
| T10-37 | auto | Remove a Status that has no Task, but a conflict in `status` uses it | The Status is not empty, so the app asks for another Status |
| T10-38 | auto | An Agent runs `git init` in a Project folder, with no commit there | The files of all Projects are in the commit, or the other Projects are in the commit and an error names this folder |
| T10-39 | auto | A Project folder is a repository with a commit | The other Projects are in the commit, and an error names this folder |
| T10-40 | auto | `record` for a Task in a Project folder that is a repository | The version is in the history, or an error. Never a silent loss |
| T10-41 | auto | A global ignore file has a rule for `*.md` or for Attachments | All files of the board are in the commit |
| T10-42 | auto | `.gitignore` in the Central Folder | `commitAll` follows it, and `record` still saves the version of the person |
| T10-43 | auto | `record` with the same text as the last commit | No commit |
| T10-44 | auto | The Central Folder is removed while the app runs | An error, and git does not make the folder |
| T10-45 | auto | A folder inside Attachments is a repository | All other files are in the commit, and an error names this folder |
| T10-46 | auto | git cannot keep the version of the person when a conflict starts | The app tries again at the next commit and before the quit, until the version is in the history |
| T10-47 | auto | The Central Folder goes away while the app is open | No message about git shows. The one message of the session stays available for a later error |
| T10-48 | auto | git fails while a different message is open | The open message stays. The message about git shows after it |
| T10-49 | auto | `index.lock` of a stopped git stays in `.git` | The app does not remove it and shows one message. When it is gone, the next commit has all changes |
| T10-50 | auto | An Agent changes the conflict field again before the answer | `Version on disk` shows the newest text. When the Agent writes the same text as the person, the conflict ends |
| T10-51 | auto | The file is broken when the person answers | An error, the conflict stays, and no file changes |
| T10-52 | auto | The write of the answer fails | An error, and the version of the person is not lost |
| T10-53 | auto | Panel with a conflict in each kind of field: Title, Description, Status, Priority, Tags, Due Date, Reminder and Checklist | The field in the conflict is locked, also for the keyboard, a drag and Undo. All other fields work |
| T10-54 | auto | The person moves the card by drag or changes the Status on the Board during a conflict in `status` | The conflict and both versions stay |
| T10-55 | auto | Two very long versions in a small window | Both sides scroll, and the buttons stay visible |
| T10-56 | auto | A letter is not finished, for example in Bangla, when a conflict locks its field | The letter is in the version of the person |
| T10-57 | auto | The Task goes to the Trash while the question is open, then Undo | The question closes, and the conflict comes back with both versions |
| T10-58 | auto | The person selects their Status, and an Agent removed this Status from `project.md` | An error, and the conflict stays |
| T10-59 | auto | Quit while an answer cannot be written | The app asks with a correct text, and the version of the person is in the history |
| T10-60 | auto | Conflict in the Status. An Agent then writes a Status that the Project does not have, or the Status gets a new name while the Task is in the Trash. The person selects the version on disk | The question shows the Status that the answer gives. The file and the panel have this Status |
| T10-61 | auto | Double click on a button of the question with four fields in the smallest window | Only one field gets an answer |
| T10-62 | auto | `New Task`, `New Project…` and `Project Settings…` in the menu while the question is open | They are off, as with the other sheets |
| T10-63 | auto | Two versions that differ only in spaces or line breaks at the ends | The question tells the person what is different |
| T10-64 | auto | Merged change in the Title and a conflict in the Description, and the file is removed before the next reload. Then an answer | The new file has the changed Title |
| T10-65 | auto | Two very long versions in the real window with the smallest height | The question stays inside the window |
| T10-66 | auto | A temporary file of a save disappears while git reads the folder | No message shows, and the next commit has all changes |
| T10-67 | auto | An error with a title and a message | VoiceOver can read both |
| T10-68 | auto | Quit while git cannot keep a version | The title is `Close before both versions are kept?` |
| T10-69 | auto | The first `git init` stops halfway, for example with a full disk | The next commit repairs `.git`, and the history works |
| T10-70 | auto | One file in the Central Folder cannot be read | All other changes are in the commit, and the message names the file |
| T10-71 | auto | The person has an open merge or rebase in the Central Folder | The app does not commit the open files. After the end of the merge, the next commit has all changes. A version of the person is still kept |
| T10-72 | auto | An answer replaces a text of an Agent | The last commit has the text on disk |
| T10-73 | auto | An inner repository that a `.gitignore` leaves out | No error |
| T10-74 | auto | Changes of the person and of an Agent while a merge, a rebase, a cherry-pick or a revert is open, then `--abort` | `git log --all` has each saved text, also when `git rebase --abort` removes it from the disk. For a rebase, the message warns about this |
| T10-75 | auto | An Agent writes the old name of a renamed Status and removes the new name from `project.md`. The person selects the version on disk | The file has the Status that the question shows |
| T10-76 | auto | A file changes while git reads it (`short read while indexing`) | The app tries again, and no message shows |
| T10-77 | auto | An answer through VoiceOver or the keyboard directly after a double click with the mouse | The answer counts |
| T10-78 | auto | A second click directly after the last answer | It does nothing in the window behind the question |
| T10-79 | auto | A cherry-pick of two commits that waits between the commits, and a `.git` with an empty `HEAD` after a full disk | No commit during the cherry-pick. The app repairs `.git` |
| T10-80 | auto | The person types in a field when a conflict locks it | The field loses the cursor and the red ring, and the next letters go to no other field |
| T10-81 | auto | Command-Delete or Delete directly after a conflict took the cursor out of a field | The Task does not go to the Trash. After the next click, Command-Delete works as before |
