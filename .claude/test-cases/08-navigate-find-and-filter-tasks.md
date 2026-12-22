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
