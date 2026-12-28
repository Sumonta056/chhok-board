# Test cases for 13: Preview Markdown

Ticket: [13-preview-markdown](../../docs/tickets/13-preview-markdown.md)

| ID | Proof | Case | Expected |
|---|---|---|---|
| T13-01 | auto | Nested lists with three levels and mixed types | The correct tree and line numbers |
| T13-02 | auto | List that starts at 5 | The first number is 5 |
| T13-03 | auto | Table with alignment, an escaped pipe, and a row with missing or extra cells | The number of cells is equal to the header |
| T13-04 | auto | Line with a pipe that is not a table | A paragraph |
| T13-05 | auto | Quote with a list, and a quote in a quote | The correct tree |
| T13-06 | auto | Code block with a language, without an end, and with Markdown inside | The text is exact |
| T13-07 | auto | Heading levels 1 to 6, and seven signs | Six levels, then a paragraph |
| T13-08 | auto | Line break in a paragraph | It stays visible |
| T13-09 | auto | Links with `https`, `mailto`, `javascript` and `file` | Only the first two stay |
| T13-10 | auto | HTML in the text | It shows as text |
| T13-11 | auto | Image with `../`, with a full path, and from a different Task | Not found |
| T13-12 | auto | 100 nested quotes | No crash |
| T13-13 | auto | Empty text and text with only spaces | No blocks |
| T13-14 | auto | Tick the correct line, a moved line, and a line outside the text | One change, no change, no change |
| T13-15 | auto | Tick in a text with Windows line ends | Only one character changes |
| T13-16 | auto | 5,000 lines | Less than 250 ms |
| T13-17 | snapshot | Example page in light and dark mode | Same as the prototype |
| T13-18 | snapshot | Wide table and long code line | They scroll, and the panel keeps its width |
| T13-19 | snapshot | Missing image | The text gives the path |
| T13-21 | manual | Select and copy text | The text is on the clipboard |
| T13-22 | manual | Tick with the keyboard and with VoiceOver | It works and has a name |
| T13-23 | manual | `https` image without a network | The page stays readable |
| T13-24 | auto | Image alone on its line directly after text, and an image inside a sentence | An image block, and a paragraph |
| T13-25 | auto | List number that is too large for `Int` | No crash |
| T13-26 | auto | Heading `# C#` | The text is `C#` |
| T13-27 | auto | Bold, italic, strikethrough and code in a line, and `snake_case_name` | The correct styles, and no italic in the name |
| T13-28 | auto | Tick for a line `- [ ] a` inside a code block | No change |
| T13-29 | auto | Second line of a list item without a marker | It stays in the item as a paragraph |
| T13-30 | auto | Table cell with a pipe inside inline code | The pipe splits the cell, and an escaped pipe does not |
| T13-31 | auto | Empty task item `- [ ]` | A normal item with the text `[ ]` |
| T13-32 | auto | Image inside a sentence, with and without an alt text | The line shows the alt text, or the source when there is no alt text |
| T13-33 | auto | Empty task item with a space at the end, `- [ ] ` | The same result as T13-31 |
| T13-34 | auto | Image without an alt text inside a link | The source is the text of the link |
| T13-35 | auto | Line at the left edge directly after a list item | The list ends, and a paragraph starts |
| T13-36 | auto | Open a Task with a Description, and an empty Task | The live editor, without the buttons Write and Preview |
| T13-37 | auto | Move the cursor through all parts of the text | The text stays exact, and nothing writes the file |
| T13-39 | auto | Type the first letter or delete all text, and an Agent changes or empties the text | The focus stays, and the editor shows the newest text |
| T13-41 | auto | The focus leaves with an unfinished letter | The letter is in the text and in the file |
| T13-42 | auto | Description in conflict | The boxes are off and the text is locked, and the boxes work after the answer |
| T13-43 | auto | Press an image of the page | It opens large |
| T13-44 | auto | Conflict question with Markdown | Both versions are pages, and their boxes are off |
| T13-46 | auto | Image source `HTTPS://a.b/c.png`, and `https:` without a host | An image from the web, and not found |
| T13-47 | auto | Two versions in conflict that look the same as pages, for example with a different link address | The question shows the exact text of both versions |
| T13-48 | auto | Image without an alt text | Its accessibility name is the file name |
| T13-49 | auto | Paste or drop an image, and leave the editor before the image is stored | The link comes into the text at the place of the cursor, and the page shows the image |
| T13-50 | auto | Tick a box on an old page after an Agent ticked the same line | The tick of the Agent stays |
| T13-51 | auto | `https` image that cannot load, for example a closed port | After a short time the page says that the image could not be loaded, with its address |
| T13-52 | auto | `https` image that is still loading | The placeholder has an accessibility name |
| T13-53 | auto | Edit, leave the editor and come back, then Undo and Redo | The undo history stays, and each step gives the exact text |
| T13-54 | auto | Undo without the focus | The Description does not change |
| T13-55 | auto | Press an `https` image that is loaded | It opens large |
| T13-58 | auto | Paste an image, leave the editor, and an Agent changes the Description before the image is stored | The text of the Agent stays, and the link comes at the moved place |
| T13-59 | auto | Paste an image, and open a different Task before the image is stored | The first Task has the Attachment, and the other Task gets no link |
| T13-60 | auto | Edit, then a change by an Agent, then Undo and Redo | They do not remove the text of the Agent |
| T13-61 | auto | `https` server that accepts the connection and never answers, and an answer with status 404 | The page says that the image could not be loaded, after 15 seconds at most |
| T13-62 | auto | The address of a web image changes while the old image loads | Only the new image shows |
| T13-63 | auto | Text without a cursor | All signs are hidden |
| T13-64 | auto | Cursor in a styled part | Only this part shows its signs, also at its edges |
| T13-65 | auto | Cursor on a heading | The heading shows its sign |
| T13-66 | auto | Cursor in and after a list or quote sign | The sign shows only when the cursor is in it |
| T13-67 | auto | Lists with levels, numbers and boxes | The correct level, number and tick |
| T13-68 | auto | Table, image and rule | Finished blocks until the cursor enters them |
| T13-69 | auto | Empty text, Windows line ends, open code and Bangla | The parts together are the exact text |
| T13-70 | auto | Lists and tables inside code | They stay code |
| T13-71 | auto | Command-click on `https`, `mailto` and `javascript` links | Only the first two have an address |
| T13-72 | auto | Tick in a nested item | Only the sign of the box changes |
| T13-73 | auto | 5,000 lines in the live editor | Less than 250 ms |
| T13-74 | auto | Undo and Redo after a tick | The tick goes away and comes back, and the cursor stays |
| T13-75 | auto | Image that loads late, and a new panel width | No block covers text or another block |
| T13-76 | auto | Click on a table row | The cursor is in this row, and the table comes back when the cursor leaves |
