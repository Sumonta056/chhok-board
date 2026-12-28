# Chhok Board

A private, local project board on one Mac. One person and their AI agents read and change the same board.

This file has the [words](#language) and all [decisions](#decisions) of the project.

## Language

**Project**:
A named body of work that appears as one entry in the sidebar and owns a set of Tasks.
_Avoid_: Space, Folder, List, Workspace

**Task**:
One unit of work inside a Project, shown as a card on the board.
_Avoid_: Ticket, Issue, Card (Card is only the visual form of a Task)

**Checklist Item**:
A small step inside a Task that is either done or not done. It is not a Task and has no properties of its own.
_Avoid_: Subtask, Todo

**Agent**:
An AI tool, such as Claude Code or Codex, that reads and changes the board while it works in a Linked Repository.
_Avoid_: Bot, Cloud

**Linked Repository**:
The code folder on the Mac that a Project is connected to. A Project has zero or one Linked Repository.
_Avoid_: Repo link, Workspace

**Status**:
A stage that a Task is in, shown as one column on the board. Each Project has its own ordered list of Statuses, and one or more of them mean "closed".
_Avoid_: Column (Column is only the visual form of a Status), State, Stage

**Priority**:
How urgent a Task is: Urgent, High, Normal, Low, or none.
_Avoid_: Severity, Importance

**Tag**:
A short colored label on a Task, used to group Tasks across Statuses.
_Avoid_: Label, Category

**Attachment**:
An image or file that belongs to one Task and is stored with it. A pasted screenshot is an Attachment.
_Avoid_: Snapshot, Upload, Asset

**Description**:
The long rich-text body of a Task.
_Avoid_: Body, Notes, Content

**Due Date**:
The day, with an optional time, by which a Task must be closed.
_Avoid_: Deadline, End date

**Reminder**:
A macOS notification that the app shows for the Due Date of an open Task.
_Avoid_: Alert, Alarm

**Board**:
The view of one Project that shows its Tasks in columns, one for each Status.
_Avoid_: Kanban, Sprint

**All Projects**:
The view that shows the open Tasks of every Project, in one section for each Project.
_Avoid_: Dashboard, Home, Inbox

**Central Folder**:
The one folder on the Mac that holds all Projects and their Tasks.
_Avoid_: Vault, Database, Library

**Agent Guide**:
The file in the Central Folder that tells an Agent the file format and the rules of the board.
_Avoid_: Prompt, Manual

## Decisions

Add a new line for each new decision. When a decision changes, keep the old line, mark it `Replaced by D<number>`, and add a new line.

| ID | Decision | Reason |
|---|---|---|
| D1 | The board is for one person on one Mac. No cloud, login or team | Simple and private |
| D2 | The app is native SwiftUI for macOS 26 and later | Fast, small, and direct access to folders |
| D3 | Plain Markdown files are the only store, not SwiftData or SQLite. Each Task is one file with a YAML header, and each Project is one folder | Agents use normal file tools, the data stays readable without the app, and git can keep the history |
| D4 | An index in memory is a cache only | No second copy can become different from the files |
| D5 | All files are in one Central Folder, `~/ChhokBoard`, not in the code repositories | Private Tasks stay out of shared git history, and the app watches one place |
| D6 | Replaced by D27. Agents use the files and a guide. No command-line tool and no MCP server in version 1 | No extra program to maintain |
| D7 | Agents can create Tasks, edit them and move them to In Progress. They do not delete or close Tasks | The person checks finished work |
| D8 | Agents find the board with a global note, and with an optional note in one repository | Works for all Projects, and can be direct for one Project |
| D9 | The app merges changes to different fields, and asks when both sides changed the same field | No lost work and few questions |
| D10 | Deleted Tasks go to the macOS Trash, and the app makes local git commits | The person can restore a wrong delete and a bad edit |
| D11 | A new Project has To Do, In Progress and Done. Each Project can change its Statuses | A simple start |
| D12 | Replaced by D26. The Description has a Write mode with styled Markdown and a Preview mode | The file text stays exact, and the page is easy to read |
| D13 | Version 1 has a Due Date and Reminders | The person asked for them |
| D14 | The look is the approved prototype: narrow sidebar, wide panel, light mode, Avenir Next | The person approved it |
| D15 | The checklist is in the header of the Task file | The text below the header is exactly the Description |
| D16 | The file name is the Task ID. It wins over the `id` in the header | A copied file cannot make two Tasks with one ID |
| D17 | A Task with an unknown Status shows in the first column with a notice. Its file does not change | No Task is hidden, and the app does not guess |
| D18 | A Project keeps at least one open and one closed Status | A Task can always be opened and closed |
| D19 | When an Agent deletes a file that the person edits, the app writes the file again | The work of the person stays |
| D20 | Version 1 cannot delete a Project. The person deletes the folder in Finder | The brief did not ask for it |
| D21 | The app changes a file for Agent instructions only after the person sees the text and clicks | These files belong to the person |
| D22 | No third-party packages | No licence and security risk |
| D23 | Each ticket has one git worktree, and the reviewer never wrote the code. A Risky ticket also has a separate tester. Small work has no ticket and no reviewer. Changed on 2026-12-27 | The full process for each change made version 1 slow |
| D24 | Only the person runs the merge into `main` | The branch is protected, and a script must not hide a merge |
| D25 | The public repository does not contain `logo.png` | Its licence is not known |
| D26 | The Description is one live Markdown editor. Signs show only at the cursor. It replaces the Write and Preview modes | The person reads and writes in one place, and the file text stays exact |
| D27 | Agents use the files and a guide. A Claude Code plugin in `integrations/claude` shows the open Tasks of the Linked Repository at the start of a session, and has one skill to read, add and start Tasks. No MCP server | Claude connects by itself, and no program must stay open |
| D28 | Each Task has a number in its Project, and shows as `Task : 01`. The app writes it in the header as `number`. The file name stays the Task ID | A number is easy to read and to tell an Agent |
