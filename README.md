# Chhok Board

A private project board for one person and their AI agents. It is a native macOS app, and all data is in plain Markdown files.

**Status:** The design and the plan are complete. The app does not exist yet. See the [progress](docs/PROGRESS.md).

## Why

AI agents such as Claude Code and Codex work well with files. Most project boards keep their data in a cloud service or a database. Chhok Board keeps one Markdown file for each task, so you and your agents can use the same board with normal file tools.

## What version 1 will do

- Show the tasks of each project as cards in To Do, In Progress and Done. You can change these statuses.
- Move and order tasks by drag or by keyboard.
- Show the open tasks of all projects in one view, with search and filters.
- Store a priority, tags, a due date with a reminder, a checklist, attachments and a Markdown description.
- Paste a screenshot directly into the description.
- Show a change of an agent on the board without a restart.
- Merge changes to different fields, and ask when you and an agent changed the same field.
- Keep a local git history of the board.

There is no cloud, no login and no team function.

## A task file

```markdown
---
id: k7m2
title: Read task files from the central folder
status: In Progress
priority: high
tags: [Files]
due: 2026-12-23
---
The app reads each file and keeps the text that it does not know.
```

The complete format is in the [plan](docs/PLAN.md#file-format).

## See the design

Open `docs/prototype/index.html` in a browser. It is an interactive prototype in one file, and it saves its example data only in your browser.

## Documents

| Document | Content |
|---|---|
| [Plan](docs/PLAN.md) | Requirements, file format, waves and pipeline |
| [Design](docs/DESIGN.md) | Colors, type, layout and behavior |
| [Glossary](GLOSSARY.md) | The words of the project and all decisions |
| [Tickets](docs/tickets/) | The work, in 16 tickets |
| [Test cases](.claude/test-cases/) | The cases that need a proof |

## Development

The app needs macOS 26 or later and Swift 6.2 or later. It uses no third-party packages.

`tools/ticket.py ready` shows the tickets that can start now. In Claude Code, `/ticket 01` builds one ticket in its own git worktree. Different subagents write the tests, the code and the review. [CLAUDE.md](CLAUDE.md) has the rules.

## Licence

This repository has no licence yet. You can read the code, but you do not have permission to reuse it.
