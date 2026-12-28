# Chhok Board: design

The person approved this design. The working reference is the [prototype](prototype/index.html). When this text and the prototype are different, ask the person.

**Direction:** a quiet teaching board. The surfaces are neutral grey, and one red accent comes from the sleeve in the logo. Status colors and screenshots give the color. The pointer stick from the logo marks the selected card, and nothing else uses it.

## Colors

| Name | Use | Light | Dark |
|---|---|---|---|
| `side` | Sidebar | `#eeeeef` | `#0f0f10` |
| `page` | Window | `#f8f8f8` | `#141415` |
| `card` | Cards, task panel | `#ffffff` | `#1d1d1f` |
| `raised` | Selected row, hover | `#e4e4e6` | `#2a2a2d` |
| `field` | Fields, buttons | `#f1f1f2` | `#232325` |
| `hairline` | Borders | `#171717` at 10% | `#ededed` at 10% |
| `ink` | Main text | `#171717` | `#ededed` |
| `second` | Labels | `#525252` | `#b0b0b5` |
| `muted` | Counts, hints | `#6b6b6e` | `#929298` |
| `accent` | Main button, check box | `#c23848` | `#c23848` |
| `accentInk` | Accent text, focus, selection | `#b32f3f` | `#f08a95` |
| `late` | Late Due Date | `#a34a07` | `#e5a45c` |

Status colors: blue `#4a86d8`, amber `#d99a1c`, green `#3f9d68`, purple `#9468c9`, teal `#2f9c9c`, pink `#c2608e`. The heading text is 62% Status color mixed with `ink`. The column is 9% Status color mixed with `page`.

## Type

Avenir Next for the interface and SF Mono for code. Bangla text uses Kohinoor Bangla. All three are part of macOS.

| Use | Size and line | Weight |
|---|---|---|
| Task title in the panel | 20 / 28 | 600 |
| Project title | 16 / 20 | 600 |
| Card title, column heading, buttons | 14 / 20 | 600 |
| Body, fields | 14 / 20 | 500 |
| Labels | 13 / 20 | 500 |
| Counts, Tags, dates | 12 / 16 | 500, equal-width digits |

## Layout

| Part | Value |
|---|---|
| Spacing steps | 4, 8, 12, 16, 20, 24, 32, 40 |
| Window | Fills the screen below the menu bar at each start, 900 by 560 minimum. Snapshots use 1472 by 916 |
| Sidebar | 72 collapsed (default), 248 expanded |
| Column | 248 to 336 wide, 16 between columns |
| Card | 12 padding, 12 radius, 8 between cards, image 128 high |
| Task panel | 704 default, 440 minimum, 320 stay free for the Board. No scroll bar |
| Controls | 32 high, 8 radius |
| Narrow toolbar | Below 800: New task shows only its icon. Below 600: the title has its own row |
| Panel on top of the Board | Window below 1180 |

## Behavior

- **Sidebar button:** below the window buttons when collapsed, and at the right of them when expanded.
- **Status sign:** an empty circle for the first open Status, a half circle for other open Statuses, and a circle with a check for a closed Status.
- **Card:** `Task : 01` in the Status color and the Priority are labels at the top, 24 high with a radius of 6. The title comes next, and then one group with Tags, Due Date, Checklist and Attachments.
- **Drag:** a 3-point line in the Status color shows the landing place, and the column color gets stronger.
- **Description:** one live Markdown editor with a 1-point `hairline` border and no background. The [demo](prototype/live-markdown.html) shows the behavior.
- **Due date and Reminder:** the icon opens a picker, and the person can also type in the field. The [demo](prototype/due-date.html) shows the behavior.
- **Calendar:** a month of one Project. A Task is a 24-high chip in its Status color. A drag to a day or to `No due date` changes the Due Date. The day below the pointer has a 2-point `accentInk` border.
- **Notice:** at the bottom for 6 seconds, with Undo when an undo is possible. While VoiceOver is on, a notice with Undo stays and has a Close button.
- **Motion:** 140 ms for hover and press. No motion with Reduce Motion.
- **Focus:** a 2-point `accentInk` ring with 2 points of space. The border of the Description changes to `accentInk` in place of the ring.

## Words

- Use the words of the glossary, in sentence case. No exclamation marks, no emoji and no period at the end of a label.
- An error says what happened and what the person can do.

| Place | Text |
|---|---|
| No Project | `No projects`, button `New project` |
| Empty column | `No tasks` |
| No result in All Projects | `No open tasks match` |
| Empty Description | `No description` |
| Delete | `Task moved to the Trash`, button `Undo` |
| Conflict in the panel | `You and an agent changed the description`, button `Compare versions` |
| Conflict question | `Which description do you want to keep?`, `Your version`, `Version on disk` |
