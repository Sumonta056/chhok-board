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
| T13-20 | manual | Command-Shift-P | The mode changes, and the focus is correct |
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
| T13-36 | auto | Open a Task with a Description, and an empty Task | Preview, and Write |
| T13-37 | auto | Change the mode with the buttons, forward and back | The text stays exact, and nothing writes the file |
| T13-38 | auto | Preview without a Description | `No description` |
| T13-39 | auto | Type the first letter or delete all text in Write, and an Agent changes or empties the text in Preview | The mode stays, and Preview shows the newest text |
| T13-40 | auto | Open different Tasks one after the other | Each opens in its own start mode |
| T13-41 | auto | Button `Preview` with an unfinished letter | The letter is on the page and in the file |
| T13-42 | auto | Description in conflict while Preview is open | The boxes are off, the mode buttons stay on, the page stays, and the boxes work after the answer |
| T13-43 | auto | Press an image of the page | It opens large |
| T13-44 | auto | Conflict question with Markdown | Both versions are pages, and their boxes are off |
| T13-45 | auto | Description with only spaces or empty lines | The Task opens in Write, and Preview shows `No description` |
| T13-46 | auto | Image source `HTTPS://a.b/c.png`, and `https:` without a host | An image from the web, and not found |
| T13-47 | auto | Two versions in conflict that look the same as pages, for example with a different link address | The question shows the exact text of both versions |
| T13-48 | auto | Image without an alt text | Its accessibility name is the file name |
| T13-49 | auto | Paste or drop an image in Write, and change to Preview before the image is stored | The link comes into the text at the place of the cursor, and Preview shows the image |
| T13-50 | auto | Tick a box on an old page after an Agent ticked the same line | The tick of the Agent stays |
| T13-51 | auto | `https` image that cannot load, for example a closed port | After a short time the page says that the image could not be loaded, with its address |
| T13-52 | auto | `https` image that is still loading | The placeholder has an accessibility name |
| T13-53 | auto | Edit in Write, change to Preview and back, then Undo and Redo | The undo history stays, and each step gives the exact text |
| T13-54 | auto | Undo while Preview is open | The Description does not change |
| T13-55 | auto | Press an `https` image that is loaded | It opens large |
| T13-56 | auto | Command-Shift-P to a window with the focus in the title, and with an open sheet | The mode changes and the title stays, and the mode stays |
| T13-57 | auto | Paste an image, change to Preview and back to Write before the image is stored | The link comes one time, at the old place of the cursor |
| T13-58 | auto | Paste an image, change to Preview, and an Agent changes the Description before the image is stored | The text of the Agent stays, and the link comes at the moved place |
| T13-59 | auto | Paste an image, and open a different Task before the image is stored | The first Task has the Attachment, and the other Task gets no link |
| T13-60 | auto | Edit in Write, then a tick in Preview or a change by an Agent, then Write and Undo | Undo does not remove the tick or the text of the Agent |
| T13-61 | auto | `https` server that accepts the connection and never answers, and an answer with status 404 | The page says that the image could not be loaded, after 15 seconds at most |
| T13-62 | auto | The address of a web image changes while the old image loads | Only the new image shows |
