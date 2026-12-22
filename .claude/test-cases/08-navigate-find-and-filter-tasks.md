# Test cases for 08: Navigate, find and filter tasks

Ticket: [08-navigate-find-and-filter-tasks](../../docs/tickets/08-navigate-find-and-filter-tasks.md)

| ID | Proof | Case | Expected |
|---|---|---|---|
| T08-01 | auto | Search in the title, the Description and the Tags | Each finds the Task |
| T08-02 | auto | Search without case, with accents and with Bangla | The Task is found |
| T08-03 | auto | Search with only spaces | All Tasks show |
| T08-04 | auto | Text, Priority and Tag together | Only Tasks that match all three |
| T08-05 | auto | Priority `none` as a filter | Only Tasks without a Priority |
| T08-06 | auto | The selected Tag no longer exists | The filter goes back to all Tags |
| T08-07 | auto | Tags that differ only by case | One entry in the list |
| T08-08 | auto | All Projects with closed Tasks | They are absent |
| T08-09 | auto | Sort order with equal Priority, with and without a date | Earlier date first, no date last |
| T08-10 | auto | Project without open Tasks | No section |
| T08-11 | auto | Numbers in the sidebar with a filter | They count all open Tasks |
| T08-12 | auto | Change of the Project | The open Task of the old Project closes |
| T08-13 | snapshot | All Projects, no result, narrow window and dark mode | Same as the prototype |
| T08-14 | snapshot | Expanded sidebar with a long Project name | The name ends with three dots |
| T08-15 | manual | Sidebar button and Command-Control-S, then restart | The state stays |
| T08-16 | manual | Command-F | The focus is in the search field |
| T08-17 | manual | Light, dark and system mode, then restart | The choice stays |
| T08-18 | manual | 20 Projects in the sidebar | The list scrolls, and the buttons stay visible |
| T08-19 | auto | Equal Priority and equal or no Due Date in All Projects | A fixed order: position, then ID. It is the same after a reload |
| T08-20 | auto | Bangla search `কল` with a Task `কুল` | The Task is not found, because the vowel sign is a part of the word |
| T08-21 | auto | The selected Tag is `Bug`, and a reload leaves only `bug` | The filter stays, and its value is the entry in the list |
| T08-22 | auto | A reload fails while a Tag filter is on | The filter stays |
| T08-23 | auto | Tags in mixed case, such as `apple`, `Bug` and `cat` | Sorted without case |
| T08-24 | auto | Search text with a line break at an end, for example from a paste | The line break does not count, and the Task is found |
| T08-25 | manual | Type a long text in the search field of a toolbar between 440 and 600 points, and change the width across 600 points | The focus and all characters stay, and the toolbar does not jump |
| T08-26 | snapshot | A long Tag is selected, and the toolbar is 800 points wide or a little more | The Project name stays readable |
| T08-27 | manual | VoiceOver elements of the toolbar | One element for each filter, in the order that shows |
| T08-28 | auto | Change to a different Project while a new Task is saved | The Task is saved, but it does not become the open Task. On All Projects it does |
| T08-29 | auto | New Task that does not match the search, the Priority or the Tag | The filter is cleared, and the card shows. A new Task that matches keeps the filter. A failed save keeps it too |
