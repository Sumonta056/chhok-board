# Chhok Board

A native macOS project board in SwiftUI. Markdown files in `~/ChhokBoard` are the only store. One person and their AI agents use the same board.

## Read first

1. `GLOSSARY.md`: the words and all decisions. Do not change a decision without the person.
2. `docs/PLAN.md`: requirements, constraints, source layout, file format and risks.
3. `docs/DESIGN.md`: read it before any interface work. `docs/prototype/index.html` is the approved reference.
4. Your task on the board, in the project `Chhok Board`. Use the skill `chhok:task`. It has the plan and the test cases.

## Commands

| Command | Use |
|---|---|
| `tools/worktree.sh start 04-sidebar` | Make the worktree and the branch `task/04-sidebar`. The name is the task number and a short title |
| `tools/worktree.sh sync 04-sidebar` | Bring `main` into the branch of a task |
| `tools/check-code.py` | Find comments and disabled tests |
| `tools/check.sh` | The full gate: code rules, build and all tests. The merge command runs it |
| `swift test --filter Name` | One test suite |
| `./build.sh`, `tools/snap.sh` | Build the app, and take snapshots |

## Work

Select the size first. Stop at the first "yes".

1. Can a defect lose or change the text or files of the person (save, merge of two writers, delete, text input, git history)? **Risky**.
2. Does it add a view, or change how the app behaves? **Normal**.
3. Is it a word, a color, a space or a simple defect? **Small**.

- **Small:** no plan and no subagent. Make a branch, change the code, run `./build.sh --install`, look at a snapshot, and commit after approval. Do not run the full test suite. The person merges the branch. The next gate tests it.
- **Normal and Risky:** `/ticket 04` plans and builds task 04 of the board. `/ticket <idea>` makes the task first.
- Never build a Normal or Risky task directly on `main`. Each one has its own worktree in `.worktrees/`. At most 2 are open at the same time, and they change different files.
- A task has at most 15 planned test cases and 5 added ones. Add a case only for lost data, a crash, or a wrong result in normal use. Show all other ideas to the person, and add a task only for the ones that they choose.
- The first line of each message to the person says what they must do, or "Nothing to do".
- Write a correction of the process in the skill or agent file. A rule that is only in the chat is gone after `/clear`.
- Only the coordinator changes the task on the board, `docs/`, `GLOSSARY.md` and this file.

## Rules

- No comments in code, scripts or tests. The line `// swift-tools-version` in `Package.swift` is the only exception.
- No third-party packages.
- Tests come first. The display name of a test says the expected result. IDs such as `T04-03` in old tests are from the tickets of version 1. Do not use them for new tests.
- Do not weaken, skip or delete a test to make it pass. When a test is wrong, stop and report it.
- Tests and snapshots use a temporary folder. Never touch `~/ChhokBoard`, `~/.claude`, `~/.codex` or `~/Applications` from a test.
- `ChhokBoardKit` has no SwiftUI. Put rules and file work there, and keep the views thin.
- Model code of a function goes in `BoardModel+<Feature>.swift`.

## Git

- Commit, merge and push need the approval of the person. One approval for local commits can cover one task.
- Only the person runs `tools/worktree.sh merge`, because it changes the protected branch `main`. Never push without a direct request.
- Commit messages say what the person can now do, for example `feat: move tasks by drag`.
