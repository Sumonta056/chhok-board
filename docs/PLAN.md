# Chhok Board: central plan

Chhok Board is a native macOS project board for one person and their Agents. All data is in Markdown files on one Mac.

This is the only plan. Other documents have one job each:

| Document | Job |
|---|---|
| [GLOSSARY.md](../GLOSSARY.md) | The words of the project and all decisions |
| [DESIGN.md](DESIGN.md) | The approved look and behavior |
| [tickets/](tickets/) | The work, with interfaces and steps |
| [PROGRESS.md](PROGRESS.md) | The state of the work. A tool writes it |
| [.claude/test-cases/](../.claude/test-cases/) | Every case that must have a proof |

## Requirements

| ID | Requirement | Tickets |
|---|---|---|
| R1 | One person, one Mac, macOS 26 and later. No cloud, no login, no App Store | 01 |
| R2 | One Central Folder, `~/ChhokBoard`. One folder for each Project, one Markdown file for each Task | 01, 03 |
| R3 | Each Task has a short, permanent ID | 01, 03 |
| R4 | The sidebar shows All Projects and each Project. It is a narrow strip by default and expands | 01, 08 |
| R5 | A Project has a name, one of 12 icons, and zero or one Linked Repository | 03, 09 |
| R6 | Statuses start as To Do, In Progress and Done. The person can add, rename, reorder, recolor and remove them | 03, 09 |
| R7 | The Board has one colored column for each Status. The person drags Tasks, and a line shows the landing place | 01, 06 |
| R8 | The position of a Task is in its file and stays after a restart | 06 |
| R9 | Search, and filters for Priority and Tag | 08 |
| R10 | Command-N and an add button in each column create a Task | 03 |
| R11 | All Projects shows open Tasks in one section for each Project, most urgent first | 08 |
| R12 | A Task has a title, Status, Priority, Tags, Due Date, Description, Checklist Items and Attachments | 04, 11 |
| R13 | The task panel is 704 points wide by default, and the person can change the width | 04 |
| R14 | The Description is a live Markdown editor. Signs show only at the cursor. The file text stays exact | 12 |
| R15 | The editor shows full Markdown with tables and images, and the person can tick task list items | 13 |
| R16 | A screenshot pasted in the Description goes into the text. Other images become Attachments only | 11, 12 |
| R17 | A card shows when its Task is late. A Reminder shows at 09:00 or at the time that the person sets | 01, 04, 15 |
| R18 | Light mode is the default. Dark mode and system mode are available. The font is Avenir Next | 01, 08, 14 |
| R19 | Agents work directly on the files and follow the Agent Guide | 05, 14 |
| R20 | A global note and an optional repository note help Agents to find the Board | 14 |
| R21 | Changes to different fields merge. The app asks when both sides change the same field | 04, 10 |
| R22 | A deleted Task goes to the Trash. The app makes local git commits in the Central Folder | 07, 10 |

**Not in version 1:** sync, accounts, teams, list view, calendar view, a global shortcut, a command-line tool, an MCP server, and a function to delete a Project.

## Constraints

- Swift tools version 6.2, Swift 6 language mode. Build with `swift build`, not with an Xcode project.
- No third-party packages. A new dependency needs the `vet-before-install` report and the approval of the person.
- No comments in code, scripts or tests.
- Markdown files are the only store. Any index in memory is a cache.
- The app never writes a file that it cannot parse, and it never removes header keys that it does not know.
- Tests and snapshots use a temporary folder. They never touch `~/ChhokBoard`, `~/.claude` or `~/.codex`.
- The Swift type for a Task is `BoardTask`, because `Task` is a Swift concurrency type.
- Parallel tickets put model code in their own file, `BoardModel+<Feature>.swift`. `BoardModel.swift` holds only the stored properties and the start. This prevents merge conflicts.

## Source layout

```text
Package.swift
Info.plist
build.sh
tools/ticket.py, tools/worktree.sh, tools/check.sh, tools/snap.sh, tools/make-icon.sh
Sources/ChhokBoardKit/      rules, files, model; no SwiftUI
  Format/    FrontMatter, BoardTask, TaskFile, BoardProject, ProjectFile
  Storage/   BoardDisk, TaskMerge, BoardOrder, FolderWatcher, GitHistory
  Model/     BoardModel, BoardModel+<Feature>, BoardFilter
  Markdown/  MarkdownStyler, MarkdownParser, MarkdownEditing
  Agents/    AgentGuide, NoteBlock
  Reminders/ ReminderPlan
Sources/ChhokBoard/         SwiftUI views and AppKit bridges
Tests/ChhokBoardKitTests/
```

## File format

This format is a contract between the app and the Agents.

```text
~/ChhokBoard/
  AGENTS.md
  CLAUDE.md
  chhok-board/
    project.md
    k7m2.md
    attachments/k7m2/drop-bug.png
```

`project.md`:

```markdown
---
name: Chhok Board
icon: board
repository: ~/Projects/chhok-board
statuses:
  - To Do | blue
  - In Progress | amber
  - Done | green | closed
---
```

`k7m2.md`:

```markdown
---
id: k7m2
number: 7
title: Restore a task from the Trash
status: To Do
priority: high
tags: [Files]
due: 2026-12-25
remind: 09:00
order: 1000
checklist:
  - "[ ] Find the original folder"
  - "[x] Handle a folder that no longer exists"
---

Put the file back in its **Project** folder.

![The dropped card](attachments/k7m2/drop-bug.png)
```

- The file name without `.md` is the Task ID. When the header `id` differs, the file name wins.
- The app sets `number`, and each Project counts from 1. When two Tasks have the same number, the newer one gets the next free number.
- Attachments are the files in `attachments/<id>/`. The header does not list them.
- Only `title` is required. The defaults are: first Status, priority `none`, no Tags, no Due Date, `remind` 09:00, last position.

## Waves

A ticket can start when all tickets that block it are done. `tools/ticket.py ready` shows these tickets. Run at most two tickets at the same time, only when they change different files. The table shows how version 1 was planned.

| Wave | Tickets at the same time | Result |
|---|---|---|
| 1 | 01 | The app shows real files |
| 2 | 02, 03, 08 | Create, find and filter. The notification risk is known |
| 3 | 04 | Safe edits |
| 4 | 05, 06, 07, 09, then 15 | Live changes, order, Trash, Project settings, Reminders |
| 5 | 10, 11, 14 | Conflicts, Attachments, Agents |
| 6 | 12 | Write mode |
| 7 | 13 | Preview mode |
| 8 | 16 | Checked version 1 |

The longest chain is 01, 03, 04, 07, 11, 12, 13, 16. More Agents cannot make the work shorter than this chain.

## Pipeline

`CLAUDE.md` says how to select the size. Small work does not use this pipeline.

```text
person: /ticket <idea>  or  /ticket 17  or  /wave
  1 plan      one page, all questions, at most 15 test cases   -> the person commits it to main
  2 trial     only Risky: 1 hour of throwaway code for the most difficult part
  3 start     tools/worktree.sh start 17    -> limits, .worktrees/17, branch ticket/17
  4 build     Normal: the builder writes tests and code
              Risky: the tester writes failing tests, then the builder makes them pass
  5 review    one new reviewer examines the full branch
  6 fix       one round, then a new reviewer examines only the fix
  7 merge     the person runs tools/worktree.sh merge 17   -> gate, main, progress update
  8 use       the person uses the app for 5 minutes        -> docs/BACKLOG.md
```

- A serious defect is lost data, a crash, or a wrong result in normal use. All other findings go to `docs/BACKLOG.md`.
- A new serious defect after the fix stops the work. The coordinator shows the cause and 2 design options.
- Only the merge command runs the full gate. Agents run the related tests.
- Each ticket merges on the day when it is ready. The other open branch then takes in `main`.
- `tools/ticket.py limits` and `tools/worktree.sh start` enforce the size line, the test case limits and the limit of 2 open tickets.

## Risks

- **Notifications:** This Mac has no code signing certificate. Ticket 02 tests early if macOS shows notifications for an app with an ad hoc signature.
- **Logo:** The source and the licence of `logo.png` are not recorded, so git ignores the file. The app must build without it. Add it to git only when the licence is known.
- **Agent rules:** Plain files cannot enforce them. The git history lets the person restore committed versions.
- **Reminders:** The app cannot update a Reminder while it is closed. A Due Date that an Agent changes counts when the app opens again.
