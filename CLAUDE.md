# Chhok Board

A native macOS project board in SwiftUI. Markdown files in `~/ChhokBoard` are the only store. One person and their AI agents use the same board.

## Read first

1. `GLOSSARY.md`: the words and all decisions. Do not change a decision without the person.
2. `docs/PLAN.md`: requirements, constraints, file format, waves and pipeline.
3. `docs/DESIGN.md`: read it before any interface work. `docs/prototype/index.html` is the approved reference.
4. Your ticket in `docs/tickets/` and its test cases in `.claude/test-cases/`.

## Commands

| Command | Use |
|---|---|
| `tools/ticket.py ready` | Tickets that can start now |
| `tools/ticket.py set 04 in-progress` | Change the state of a ticket and update the progress |
| `tools/ticket.py cases 04` | Check that each test case has a proof |
| `tools/worktree.sh start 04` | Make the worktree and the branch of a ticket |
| `tools/worktree.sh sync 04` | Bring `main` into the branch of a ticket |
| `tools/check.sh 04` | The full gate: comments, build, tests, test cases |
| `swift test --filter Name` | One test suite |
| `./build.sh`, `tools/snap.sh` | Build the app, and take snapshots. Ticket 01 creates them |

## Work

- `/wave` builds all tickets that can start now, in parallel worktrees. `/ticket 04` builds one ticket.
- Never build a ticket directly on `main`. Each ticket has its own worktree in `.worktrees/`.
- Only the coordinator changes `docs/tickets/`, `docs/PROGRESS.md`, `GLOSSARY.md` and this file.
- `docs/PROGRESS.md` is generated. Do not edit it by hand.

## Rules

- No comments in code, scripts or tests. The line `// swift-tools-version` in `Package.swift` is the only exception.
- No third-party packages.
- Tests come first. Each automatic test case has a test with its ID in the display name: `@Test("T04-03 ...")`.
- Do not weaken, skip or delete a test to make it pass. When a test is wrong, stop and report it.
- Tests and snapshots use a temporary folder. Never touch `~/ChhokBoard`, `~/.claude`, `~/.codex` or `~/Applications` from a test.
- `ChhokBoardKit` has no SwiftUI. Put rules and file work there, and keep the views thin.
- Model code of a ticket goes in `BoardModel+<Feature>.swift`.

## Git

- Commit, merge and push need the approval of the person. One approval for local commits can cover one ticket or one wave.
- Only the person runs `tools/worktree.sh merge`, because it changes the protected branch `main`. Never push without a direct request.
- Commit messages say what the person can now do, for example `feat: move tasks by drag`.
