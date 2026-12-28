# Chhok Board: central plan

Chhok Board is a native macOS project board for one person and their Agents. All data is in Markdown files on one Mac.

Version 1 is done. New work is in Tasks on the board, in the Project `Chhok Board`. Other documents have one job each:

| Document | Job |
|---|---|
| [GLOSSARY.md](../GLOSSARY.md) | The words of the project and all decisions |
| [DESIGN.md](DESIGN.md) | The approved look and behavior |

## Requirements

| ID | Requirement |
|---|---|
| R1 | One person, one Mac, macOS 26 and later. No cloud, no login, no App Store |
| R2 | One Central Folder, `~/ChhokBoard`. One folder for each Project, one Markdown file for each Task |
| R3 | Each Task has a short, permanent ID |
| R4 | The sidebar shows All Projects and each Project. It is a narrow strip by default and expands |
| R5 | A Project has a name, one of 12 icons, and zero or one Linked Repository |
| R6 | Statuses start as To Do, In Progress and Done. The person can add, rename, reorder, recolor and remove them |
| R7 | The Board has one colored column for each Status. The person drags Tasks, and a line shows the landing place |
| R8 | The position of a Task is in its file and stays after a restart |
| R9 | Search, and filters for Priority and Tag |
| R10 | Command-N and an add button in each column create a Task |
| R11 | All Projects shows open Tasks in one section for each Project, most urgent first |
| R12 | A Task has a title, Status, Priority, Tags, Due Date, Description, Checklist Items and Attachments |
| R13 | The task panel is 704 points wide by default, and the person can change the width |
| R14 | The Description is a live Markdown editor. Signs show only at the cursor. The file text stays exact |
| R15 | The editor shows full Markdown with tables and images, and the person can tick task list items |
| R16 | A screenshot pasted in the Description goes into the text. Other images become Attachments only |
| R17 | A card shows when its Task is late. A Reminder shows at 09:00 or at the time that the person sets |
| R18 | Light mode is the default. Dark mode and system mode are available. The font is Avenir Next |
| R19 | Agents work directly on the files and follow the Agent Guide |
| R20 | A global note and an optional repository note help Agents to find the Board |
| R21 | Changes to different fields merge. The app asks when both sides change the same field |
| R22 | A deleted Task goes to the Trash. The app makes local git commits in the Central Folder |

**Not in version 1:** sync, accounts, teams, list view, a global shortcut, a command-line tool, an MCP server, and a function to delete a Project.

## Constraints

- Swift tools version 6.2, Swift 6 language mode. Build with `swift build`, not with an Xcode project.
- No third-party packages. A new dependency needs the `vet-before-install` report and the approval of the person.
- No comments in code, scripts or tests.
- Markdown files are the only store. Any index in memory is a cache.
- The app never writes a file that it cannot parse, and it never removes header keys that it does not know.
- Tests and snapshots use a temporary folder. They never touch `~/ChhokBoard`, `~/.claude` or `~/.codex`.
- The Swift type for a Task is `BoardTask`, because `Task` is a Swift concurrency type.
- Each function has its model code in its own file, `BoardModel+<Feature>.swift`. `BoardModel.swift` holds only the stored properties and the start. This prevents merge conflicts.

## Source layout

```text
Package.swift
Info.plist
build.sh
tools/check-code.py, tools/check.sh, tools/worktree.sh, tools/snap.sh, tools/make-icon.sh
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

## Risks

- **Notifications:** This Mac has no code signing certificate. The app has an ad hoc signature.
- **Logo:** The source and the licence of `logo.png` are not recorded, so git ignores the file. The app must build without it. Add it to git only when the licence is known.
- **Agent rules:** Plain files cannot enforce them. The git history lets the person restore committed versions.
- **Reminders:** The app cannot update a Reminder while it is closed. A Due Date that an Agent changes counts when the app opens again.
