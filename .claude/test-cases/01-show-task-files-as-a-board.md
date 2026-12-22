# Test cases for 01: Show task files as a board

Ticket: [01-show-task-files-as-a-board](../../docs/tickets/01-show-task-files-as-a-board.md)

| ID | Proof | Case | Expected |
|---|---|---|---|
| T01-01 | auto | Header without changes is written | The text is the same byte for byte |
| T01-02 | auto | One known key changes | Only the lines of that key change |
| T01-03 | auto | Unknown keys, YAML comments and multi-line values | They stay byte for byte |
| T01-04 | auto | Windows line ends | The file loads, and a save keeps the line ends |
| T01-05 | auto | Byte order mark at the start | The file loads |
| T01-06 | auto | `---` inside the Description | It stays in the Description |
| T01-07 | auto | Values with colon, `#`, quotes, backslash, spaces at the ends, `[x]`, `true`, empty text and Bangla | Each value is the same after write and read |
| T01-08 | auto | Inline list, block list, empty list, and a list value with a comma | All give the same values |
| T01-09 | auto | No header, open header, and a header line without a colon | Each gives its own error with the line number |
| T01-10 | auto | Empty file and a file with only a header | An error for the first, an empty Description for the second |
| T01-11 | auto | File that is not UTF-8 | A file problem, and the app does not stop |
| T01-12 | auto | Dates `2026-02-30`, `25/12/2026` and 29 February in a normal year | All are refused |
| T01-13 | auto | Times `9:05`, `24:00` and `09:60` | `09:05`, refused, refused |
| T01-14 | auto | Priority `High` and priority `soon` | `high`, and an error that names the key |
| T01-15 | auto | `due: tomorrow` | An error that names the key and the value |
| T01-16 | auto | Missing title | An error that names the key |
| T01-17 | auto | Header `id` is different from the file name | The file name wins |
| T01-18 | auto | Only a title | All defaults are correct |
| T01-19 | auto | Checklist entry without a box | An item that is not done |
| T01-20 | auto | Order as a whole number, as a decimal, as `nan` and as text | 1000, 1500.5, refused, refused |
| T01-21 | auto | 2,000 new IDs | All are unique and match the pattern |
| T01-22 | auto | Status names that are empty, equal without case, or contain a pipe | Each gives its own error |
| T01-23 | auto | Remove the last open or the last closed Status | An error, and no change |
| T01-24 | auto | Unknown Status color | Blue, and the file does not change |
| T01-25 | auto | Missing `statuses` key | The three default Statuses |
| T01-26 | auto | Folder names from spaces, signs, Bangla, `../..`, an empty name and an existing name | Safe and unique names |
| T01-27 | auto | Central Folder does not exist | The app creates it and shows an empty board |
| T01-28 | auto | Central Folder is a file or has no read permission | An error that the window can show |
| T01-29 | auto | One broken Task between good Tasks | One problem, and all good Tasks load |
| T01-30 | auto | Broken `project.md` | One problem, and the other Projects load |
| T01-31 | auto | Hidden files, other file types, `AGENTS.md` and `CLAUDE.md` | They are not Tasks |
| T01-32 | auto | Symbolic link in a Project folder | The app does not follow it |
| T01-33 | auto | Attachments folder without a Task | No crash and no Task |
| T01-34 | auto | Tasks with equal order and with no order | Sorted by ID, and those without order are last |
| T01-35 | auto | Place in the middle, at the start, at the end and in an empty column | 1500, one step lower, one step higher, 1000 |
| T01-36 | auto | No space between two orders, or a neighbor without order | The column gets new numbers in steps of 1000 |
| T01-37 | auto | Drop above the middle, below the middle, below all, and on the same card | The correct next Task |
| T01-38 | auto | Task with an unknown Status | First column, marked, and the file does not change |
| T01-39 | auto | Late, due today, closed and late, no date | Only the first is late |
| T01-40 | auto | Date text for today, tomorrow, this year, next year and late | The correct five texts |
| T01-41 | auto | Loading a full example board | No file in the folder changes |
| T01-42 | snapshot | Example board in light and dark mode | Same as the prototype |
| T01-43 | snapshot | Empty board and load error | The state is explained, with a button for the error |
| T01-44 | snapshot | Long title, long word, 12 Tags and a missing image | The card stays in its width |
| T01-45 | manual | Pointer on a sidebar icon, and VoiceOver on it | Both give the Project name |
| T01-46 | auto | A value contains a Windows line end, a carriage return or a tab | The value is the same after write and read, and the header stays valid |
| T01-47 | auto | File with a byte order mark is saved, with and without a changed key | The mark stays |
| T01-48 | auto | Windows and Unix line ends in one file, and one key changes | All other lines and the Description stay byte for byte |
| T01-49 | auto | The same key two times | `badLine` with the line number of the second key |
| T01-50 | auto | `key:` without a value, and an empty block list | The first reads as empty text. The second is written as `[]` and reads as an empty list |
| T01-51 | auto | `title: A # note` and `tags: [a, b] # note` | `A`, and the list `a`, `b` |
| T01-52 | auto | `'it''s'` in single quotes, as a value and in a list | `it's` |
| T01-53 | auto | `title:A` without a space, and `--- ` with a space at the end | `badLine` for the first. The second is a correct header line and stays byte for byte |
| T01-54 | auto | No closing `---`, and Description text without a colon | `unclosedHeader`, not `badLine` |
| T01-55 | auto | File with only a header gets its first Description | One empty line is before the Description |
| T01-56 | auto | Dates `+026-12-25`, `2026-+1-25`, `2026-12-25-`, `2026--12-25`, `২০২৬-১২-২৫` and `2026-2-5` | All are refused |
| T01-57 | auto | Times `+9:05`, `-0:30`, `09:+5`, `09:05:`, `০৯:০৫`, `9:5` and `009:05` | All are refused |
| T01-58 | auto | The calendar of the Mac is Buddhist, Japanese or Islamic | Day from a Date gives the Gregorian day in the time zone of that calendar |
| T01-59 | auto | A used ID has capital letters, such as `K7M2` | The new ID is not `k7m2` |
| T01-60 | auto | `due:`, `priority:`, `order:`, `remind:`, `tags:`, `checklist:` or `status:` without a value | Same as a missing key |
| T01-61 | auto | `title:` is empty or only spaces | `missingKey("title")` |
| T01-62 | auto | Status that is only spaces | The default Status |
| T01-63 | auto | `tags: Files`, and `tags: Files, UI` | One Tag `Files`, and the two Tags `Files` and `UI` |
| T01-64 | auto | `remind: 25:00` with and without `due` | An error that names the key and the value, and ignored. The line stays when another field changes |
| T01-65 | auto | Due Date is removed when the file has `remind` | Both lines go away |
| T01-66 | auto | Priority, Tags, order or checklist goes back to its default when the file has the key | The key goes away |
| T01-67 | auto | Order `inf`, `1e999` and `0x10` | All are refused with an error that names the key |
| T01-68 | auto | Order `1e20` is read and written | No crash, and the same value |
| T01-69 | auto | Checklist entry `[X] One` | Done, with the text `One`. The entry stays the same until the checklist changes |
| T01-70 | auto | Checklist entries `[ ]` and `[x]` without text | Items with empty text, not done and done |
| T01-71 | auto | A list as `title`, `status`, `priority`, `due`, `remind` or `order` | `badValue` with the key, and the entries with `, ` between them |
| T01-72 | auto | `title: >` or a title with a pipe, and the text on the next lines | `badValue` for `title` |
| T01-73 | auto | Checklist entries with keys on more than one line, and `tags: {a: b}` | `badValue` with the key, so that a save cannot destroy the data |
| T01-74 | auto | File without `id` and `status`, and another field changes | The save adds `status` and does not add `id` |
| T01-75 | auto | Move a Status forward, from 0 to 2 of 3 | `to` is the index after the move, so the Status is last |
| T01-76 | auto | Move a Status with `from` or `to` outside the list | No change and no crash |
| T01-77 | auto | Project file with no `name`, or with a blank one | `missingKey("name")`, and the file is not written |
| T01-78 | auto | `statuses: []` | The three default Statuses. The text stays until the Statuses change |
| T01-79 | auto | All Statuses in a file are open, or all are closed | The file loads as it is, and a save keeps it. A new Status goes last when none is closed, and first when all are closed. `setClosed` can repair the list |
| T01-80 | auto | The same Status name two times in a file, also with different case | `badValue` for `statuses` with the second name |
| T01-81 | auto | Status entry with an empty name, and an empty entry | `badValue` for `statuses` |
| T01-82 | auto | Status entry with only a name, and with a name and `closed` | Blue and open, and blue and closed |
| T01-83 | auto | Status entry with a fourth part, or with a third part that is not `closed` | `badValue` for `statuses`, so that a save cannot destroy the text |
| T01-84 | auto | Color and `closed` in capitals, and pipes without spaces | They are read as usual. The text stays until that Status changes |
| T01-85 | auto | `statuses` as plain text on one line, not as a list | One Status |
| T01-86 | auto | Rename a Status to the same name, or change only its case | Allowed |
| T01-87 | auto | Add or rename a Status with spaces around the name | The spaces go away before the checks |
| T01-88 | auto | Status name with a line end | `badCharacter` |
| T01-89 | auto | Rename, remove, close or color a Status that does not exist | No change and no error |
| T01-90 | auto | A new Status when all six colors are used | The colors repeat in their order, by the number of Statuses, so the seventh is blue |
| T01-91 | auto | Used folder `Home-Server` and the new name `Home Server` | `home-server-2`, because the Mac disk sees both names as one folder |
| T01-92 | auto | `Café` in the two Unicode forms, one as a used folder and one as the new name | `café-2` |
| T01-93 | auto | Project name of 300 Bangla letters | The folder name has at most 80 characters before the number, and the disk accepts it |
| T01-94 | auto | Bangla name with a zero-width joiner or non-joiner, such as `র‍্যাব` | The sign goes away, and the word is not split |
| T01-95 | auto | The Status list changes when entries have quotes, a note on the line, or comment lines between them | Comment lines stay below the list. Quotes and notes on the Status lines go away |
| T01-96 | auto | `status(named:)` with a different case | `nil`, because the app does not guess (D17) |
| T01-97 | auto | Task file `UP.MD` with capitals in the extension | It is a Task with the ID `UP` |
| T01-98 | auto | `agents.md`, `claude.md` and `Project.md` with other capitals | They are the special files, not Tasks and not problems |
| T01-99 | auto | Task `K7.md` with the folder `attachments/k7` | The Task gets the Attachments, because the Mac disk sees one name |
| T01-100 | auto | File names `my plan.md` and `v1.2 plan.md` | The IDs are `my plan` and `v1.2 plan` |
| T01-101 | auto | Folder with the name `x.md` in a Project | Not a Task and not a problem |
| T01-102 | auto | Task file or `project.md` is a symbolic link | Not followed, and one problem for the link |
| T01-103 | auto | The Central Folder itself is a symbolic link to a folder | It loads. The rule about links is only for items inside it |
| T01-104 | auto | The Central Folder is a symbolic link to a folder that does not exist | An error, and no new folder at the target |
| T01-105 | auto | One Project folder without read permission | One problem with the path of the folder, and the other Projects load |
| T01-106 | auto | One Task file, or one `attachments/<id>` folder, without read permission | One problem with its path, and all other Tasks load, also the Task of that folder |
| T01-107 | auto | Hidden files and folders in `attachments/<id>` | They are not Attachments |
| T01-108 | auto | Attachments `x10.png` and `x9.png` | Sorted as in Finder: `x9.png`, then `x10.png` |
| T01-109 | auto | Projects `apple`, `Banana`, `Work 10` and `Work 9`, and two Projects with equal names | Sorted as in Finder, without case. Equal names sort by folder name |
| T01-110 | auto | Two or more problems in two or more Projects | Sorted by path |
| T01-111 | auto | Attachment name with a space, `(`, `)`, `%`, `#` or Bangla | `link` is percent-encoded for these ASCII signs, Bangla letters stay, and decoding gives the path. The ID folder follows the same rule |
| T01-112 | auto | The parent of the Central Folder does not exist | `load()` creates all missing folders |
| T01-113 | auto | `createProject` before the first `load()`, when the Central Folder does not exist | It creates the Central Folder and the Project |
| T01-114 | auto | `createProject` with an empty name or only spaces | An error, and no new folder |
| T01-115 | auto | Hidden folder in the Central Folder with a `project.md` | Not a Project and not a problem |
| T01-116 | auto | Place at the start or the end beside a very large order, `-1e20` and `1e20` | The place is correct. When the next step gives no new number, the column gets new numbers in steps of 1000 |
| T01-117 | auto | Place between `1e16` and `1e16 + 2`, and between `1.2e308` and `1.5e308` | The place is correct, and all orders are finite. When the middle is not between the neighbors, the column gets new numbers |
| T01-118 | auto | Place a Task before itself | Nothing changes |
| T01-119 | auto | Place a Task where it is already, also as the last Task and without an order | Nothing changes |
| T01-120 | auto | The next Task is not in the column | The Task goes to the end, and no crash |
| T01-121 | auto | Place in a column that is not sorted | The same result as in the sorted column |
| T01-122 | auto | Frames that are not sorted from top to bottom | The same slot as with sorted frames |
| T01-123 | auto | Drop exactly on the middle of a card | It counts as below the middle |
| T01-124 | auto | No frames, or only the frame of the dragged card | `nil`, so the drop goes to the end |
| T01-125 | auto | Text in double quotes with YAML escapes, such as `\u0995`, `\u2014`, `\ud83d\ude00`, `\U0001F600`, `\xE9` and `\/`, as a value, in an inline list and in a block list | The correct text, and a save of a different field keeps the line byte for byte |
| T01-126 | auto | Block list entry in quotes that cannot be read: an unknown escape, half of a surrogate pair, or no closing quote | `badValue` with the key, and a save is refused |
| T01-127 | auto | Checklist entry `{text: One, done: true}` on one line without quotes | `badValue` for `checklist`, so that a save cannot destroy the data |
| T01-128 | auto | Checklist entry `[ ] Fix bug #12 now` without quotes | The full text stays, also after a tick of another item |
| T01-129 | auto | Block list entry without quotes that starts with `[` but not with a check box, and has a note after ` #`, such as the Status `[WIP] Doing` with a color and a note | The note is not part of the value, and the color is correct |
| T01-130 | auto | Checklist entry `text: "Fix bug #12 now"` without quotes around the entry | `badValue` for `checklist`, so that a save cannot destroy the data. `Fix login: check it` stays normal text |
| T01-131 | auto | A value with control characters, such as U+0085 and U+001B, is written | They are written as escapes in double quotes, and the value is the same after a read |
| T01-132 | auto | Checklist entries `Fix: "Save" button does nothing` and `Rename: 'Done' to 'Closed'` without quotes around the entry | They stay normal text, also after a save |
| T01-133 | auto | `text:  "Fix bug #12 now"` with two spaces after the colon, and `Fix: "Save #12" button` | `badValue` for `checklist`, because the text after ` #` would go away at a save |
