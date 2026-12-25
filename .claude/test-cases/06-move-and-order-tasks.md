# Test cases for 06: Move and order tasks

Ticket: [06-move-and-order-tasks](../../docs/tickets/06-move-and-order-tasks.md)

| ID | Proof | Case | Expected |
|---|---|---|---|
| T06-01 | auto | Move in one column, up and down | The correct order on disk |
| T06-02 | auto | Move to a different column, first, middle and last | The correct Status and order |
| T06-03 | auto | Move to an empty column | The Task is there |
| T06-04 | auto | Move to its own position | No file changes |
| T06-05 | auto | One normal move | Only one file changes |
| T06-06 | auto | Move with a filter that hides Tasks | The hidden Tasks keep their position |
| T06-07 | auto | Move of a Task with an unknown Status | The file gets the new Status |
| T06-08 | auto | 100 moves to the same position | The order is still correct |
| T06-09 | auto | Order after a restart | The same |
| T06-10 | auto | Agent changes the order during a drag | No crash and no lost Task |
| T06-11 | auto | Keyboard move at each edge | Nothing changes |
| T06-12 | auto | Keyboard move with a filter | One visible position |
| T06-13 | auto | Move into a closed Status | The Task is closed and is not in All Projects |
| T06-14 | snapshot | Landing line in the middle and at the end | Same as the prototype |
| T06-15 | manual | Drag to the top and bottom edge of a long column | The column scrolls |
| T06-16 | manual | Drag outside the window, and Escape during a drag | Nothing changes |
| T06-17 | manual | Drag to a different Project window or app | Nothing changes |
| T06-18 | manual | Option and arrow keys | The focus stays on the card |
| T06-19 | manual | VoiceOver actions | The four moves work and are announced |
| T06-20 | auto | Move to a Status that the Project does not have | No file changes, and the Task stays in its place |
| T06-21 | auto | Move of a Task that does not exist | Nothing changes, and no file is made |
| T06-22 | auto | Task with an unknown Status, dropped at its own position in the first column | The file gets the Status of the first column |
| T06-23 | auto | With a filter, drop a Task at its own visible position | No file changes, and the hidden Tasks keep their position |
| T06-24 | auto | Agent changes the Status on disk while a move to a different Status is not saved | The app reports a conflict, and no Task is lost |
| T06-25 | auto | Keyboard move of a Task that the filter hides | Nothing changes |
| T06-26 | manual | Hold Option and an arrow key so that the key repeats | The card stops at the edge, and the focus stays on it |
| T06-27 | auto | Pointer less than 40 points from the top edge, from the bottom edge, and between them | Scroll up, scroll down and no scroll |
| T06-28 | auto | Drop below the last loaded card of a long column, and below the last card of all | Before the next card that is not loaded, and at the end |
| T06-29 | manual | Option and an arrow key again, before the moved card has the focus | The same Task moves, or nothing changes. A different Task never moves |
| T06-30 | snapshot | Landing line in an empty column | Same as the prototype |
| T06-31 | snapshot | Search, clear the search, then drag to the same place as in T06-14 | The landing line is in the same place as without the search |
| T06-32 | auto | Move beside a Task with an unknown Status, with and without orders in the files | The file of that Task never changes (D17). The other Tasks keep their order. When the exact place needs a change of that file, the moved Task goes to its place among the other Tasks |
| T06-33 | manual | Drag after a fast scroll to the end and back, and after a keyboard move to a different column and back | The Task lands at the pointer |
| T06-34 | manual | In a narrow window, drop a card on the open task panel that lies on top of the Board | Nothing changes, the same as on the sidebar, and no landing line shows for a column below the panel |
| T06-35 | auto | Move to the end below, and to the top above, a Task with an unknown Status and an extreme order such as 1e19 | The moved Task gets the exact place, and the unknown file does not change |
| T06-36 | manual | In a narrow window with the panel open, an edit cannot be saved. Close the window, select `Keep open`, then drop a card on the panel | Nothing changes, and no landing line shows |
