---
name: wave
description: Build all Chhok Board tickets that can start now, in parallel worktrees with subagents, and merge them one after the other.
argument-hint: "[numbers]"
disable-model-invocation: true
---

# Build one wave

Read `.claude/skills/ticket/SKILL.md` first. Each ticket in the wave follows that pipeline. This file adds only the rules for parallel work.

1. Run `tools/ticket.py ready`. Take the numbers from the person, or the first four tickets in the list. Never run more than four.
2. Show the tickets and ask one time for local commits on all their branches.
3. Run `tools/worktree.sh start <number>` for each ticket, one after the other.
4. Start the first agent of all tickets in one message, so that they run at the same time.
5. When an agent finishes, start the next step of its ticket at once. Do not wait for the other tickets. The stages in one ticket stay in order.
6. When a ticket needs the person, collect the question and continue with the other tickets.
7. Merge one ticket at a time, the lowest number first. The person runs each merge command.
8. After each merge, run `tools/worktree.sh sync <number>` for each open ticket that finished its stages, and run its gate again.
9. At the end, show `docs/PROGRESS.md` and the next wave. Ask before you start it.

When one ticket fails, leave its worktree as it is, report the reason, and finish the others.
