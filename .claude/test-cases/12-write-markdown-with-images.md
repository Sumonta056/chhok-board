# Test cases for 12: Write Markdown with images

Ticket: [12-write-markdown-with-images](../../docs/tickets/12-write-markdown-with-images.md)

| ID | Proof | Case | Expected |
|---|---|---|---|
| T12-01 | auto | All styles in one line, with Bangla | Correct ranges |
| T12-02 | auto | Markers inside code | No other style |
| T12-03 | auto | Open code block | The rest is code |
| T12-04 | auto | Emoji before a bold word | The range is correct in UTF-16 |
| T12-05 | auto | `2 * 3 * 4` and `snake_case_name` | No italic |
| T12-06 | auto | Empty text and only line breaks | No crash and no style |
| T12-07 | auto | 5,000 lines | Less than 250 ms |
| T12-08 | auto | Return in a list, a numbered list at 9, a task list and an indented list | The correct next marker |
| T12-09 | auto | Return in an empty item | The list ends |
| T12-10 | auto | Return in the middle of an item | The rest goes to the new item |
| T12-11 | auto | Return in a code block | No list marker |
| T12-12 | auto | Bold and italic: add, remove, without a selection, and at the end of the text | Correct text and selection |
| T12-13 | auto | Image link at the start, in the middle of a line and at the end | The link is on its own line |
| T12-14 | snapshot | Write mode in light and dark mode | Same as the prototype |
| T12-15 | manual | Type `ছক বোর্ড` with a Bangla input method | No letter is lost |
| T12-16 | manual | Type Japanese with an input method | The composition is not interrupted |
| T12-17 | manual | Paste a screenshot, then Undo | The link goes away, and the text is as before |
| T12-18 | manual | Paste text from Safari and an image from a web page | Plain text, and an image with a link |
| T12-19 | manual | Type quotes and two dashes | They stay as typed |
| T12-20 | manual | Undo and Redo after 20 edits | Each step is correct |
| T12-21 | manual | Agent changes the Description while the editor has no edit | The new text shows, and the cursor is valid |
| T12-22 | auto | Return with the cursor before the marker, `^- one` | An empty line comes above, and `- one` stays. No second marker |
| T12-23 | auto | Return with selected text in an item, `- o^ne^` | The selected text goes away: `- o`, then `- ` on a new line |
| T12-24 | auto | Command-I on a bold word, `**^b^**` | `***b***`. The bold stays |
| T12-25 | auto | Command-B or Command-I on a selection that includes its markers, `^**b**^` | The markers go away. No double markers |
| T12-26 | auto | Image link with selected text | The link replaces the selection, as in a normal paste |
| T12-27 | auto | Command-B or Command-I on a selection that ends with a line break, that has more than one line, or that starts with a list marker | Each line with text gets its own markers. Line breaks, empty lines and list markers stay outside: `**one line**`, then the line break. The same shortcut again gives the first text |
| T12-28 | auto | Command-B on the selection `**a** and **b**`, and Command-I on `*a* and *b*` | `**a and b**` and `*a and b*`. No loose markers |
| T12-29 | auto | Command-B and Command-I with a keyboard layout that has no Latin letters, for example Bangla | The markers are added, as with a Latin layout |
