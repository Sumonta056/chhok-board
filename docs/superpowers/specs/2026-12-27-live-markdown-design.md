# Live Markdown: design

The person reads and writes the Description in one place. The buttons Write and Preview go away. The approved reference is the [demo](../../prototype/live-markdown.html), with the choice "At the cursor".

## Goals

- The Description looks like a finished page while the person types.
- The file text stays exact. A click or a cursor move never changes the file.
- Undo, screenshot paste, the find bar, Bangla text entry and live changes from Agents continue to work.

## Not in this work

- A table editor with cells. The person edits a table as Markdown text.
- A setting for the signs. The choice "On the whole line" is only in the demo.
- A change to the conflict window. It keeps `MarkdownPreview`, which stays read-only there.

## Behavior

| Part | Cursor outside | Cursor inside |
|---|---|---|
| Bold, italic, strikethrough, code, link | Signs hidden | Signs of this part show |
| Heading | `#` hidden | `#` shows when the cursor is on the line |
| List item | Bullet or number | The Markdown sign shows only when the cursor is in the sign |
| Task list item | Check box | As a list item. One click ticks the box and does not move the cursor |
| Quote | Bar at the left | `>` shows only when the cursor is in the sign |
| Code block | Grey block, fences hidden | Fences show |
| Table | Finished table | The full Markdown text of the table |
| Image alone on a line | Finished image | The Markdown text, with the image below it |
| Rule | Line | `---` |

- A selection that touches a part counts as the cursor inside it.
- Without focus, all signs hide.
- Copy gives the exact Markdown text.
- A click on a table or an image puts the cursor in its text. A double click on an image opens it large.
- Command-click opens a web or mail link. Other links do not open.
- During a conflict of the Description the editor is locked, and the check boxes are off.
- An empty Description shows the empty field. The text `No description` goes away.
- Command-Shift-P has no function.
- VoiceOver reads the check boxes, tables and images by name.

## Look

- The field has no background of its own. It has a 1-point `hairline` border with a radius of 8.
- With focus, the 1-point border changes to `accentInk`. It replaces the 2-point focus ring for this field only.
- The text has 12 points of space to the border. The edges of the field align with the heading.
- Code blocks and table headings use `field`, as they do now.
- The hint about the screenshot stays below the field.

## Approaches

| Approach | Trade-off |
|---|---|
| **A. Extend `MarkdownTextView` (chosen by the person)** | One selection and one undo history. Space for tables and images is the difficult part |
| B. Change only the clicked block into an editor | Simple, but selection and undo stop at the edge of a block |
| C. A web editor | Needs a third-party package, which D22 does not permit |

## Structure

- `ChhokBoardKit` decides which signs show. Its input is the text and the selection. Its output is styled ranges, hidden ranges and replaced blocks. It has no SwiftUI, and tests cover it directly.
- `MarkdownTextView` applies the result to the TextKit 2 layout. The text storage always contains the exact Markdown text.
- Tables and images use the current views of `MarkdownPreview`, on top of space that the layout keeps free.
- A tick is an edit of the text, so Undo takes it back. The editor refuses a tick on a line that an Agent changed.
- A cursor move restyles only the parts that change. The limit for 5,000 lines stays 250 ms.

## Order

1. A small test build shows that TextKit 2 can hide signs and keep space for a table and an image. If it fails, the work stops and the person decides.
2. Rules in `ChhokBoardKit`.
3. Signs, bullets, check boxes, quotes and code blocks in the editor.
4. Tables and images.
5. Removal of the two buttons, and the changes to the documents.

## Changes to decisions and tests

- D26 replaces D12: "The Description is one live Markdown editor. Signs show only at the cursor."
- R14, R15 and R16 in `docs/PLAN.md` and the Description and Focus rules in `docs/DESIGN.md` change.
- The ticket 13 tests that use the two modes get replacements. Tests about ticks, late images, undo and locked fields keep their promise and use the live editor.
- The person asked for this work without a ticket. The new test cases are T13-63 to T13-76.
