---
name: wave
description: Build at most two Chhok Board tickets that change different files, in parallel worktrees, and merge each one when it is ready.
argument-hint: "[numbers]"
disable-model-invocation: true
---

# Build one wave

Read `.claude/skills/ticket/SKILL.md` first. Each ticket in the wave follows that pipeline. This file adds only the rules for parallel work.

1. Run `tools/ticket.py ready`. Take the numbers from the person, or the first two tickets in the list. Never run more than two.
2. Compare the `Files` parts of the tickets. When they name the same file, build the tickets one after the other.
3. Ask all open questions of both tickets now, and ask one time for local commits on their branches.
4. For a night run, ask the person to connect the power, keep the lid open and run `caffeinate -i` in a separate Terminal window.
5. Run `tools/worktree.sh start <number>` for each ticket, one after the other. Then start the first agent of both tickets in one message.
6. When an agent finishes, start the next step of its ticket at once. The slices in one ticket stay in order.
7. When a ticket needs the person, ask in the first line of the message and continue with the other ticket.
8. Merge each ticket when it is ready, in any order. Let the running agents finish, and start no new agent until the merge command ends.
9. After a merge, run `tools/worktree.sh sync <number>` for the other ticket, and run its related tests. Its own merge command runs the full gate.
10. At the end, show `docs/PROGRESS.md`, the new rows of `docs/BACKLOG.md` and the open manual checks in one list. Ask before you start the next wave.

When one ticket fails, leave its worktree as it is, report the reason, and finish the other one.
