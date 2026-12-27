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
