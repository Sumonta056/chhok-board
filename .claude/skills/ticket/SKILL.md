---
name: ticket
description: Plan or build one Normal or Risky Chhok Board ticket in its own worktree, with one review, up to a merge that the person runs.
argument-hint: <number or idea>
disable-model-invocation: true
---

# Build one ticket

You are the coordinator. You do not write product code or tests. Read `CLAUDE.md` first. It says how to select the size.

The first line of each message to the person says what they must do, or "Nothing to do".

Start a new agent for each step. Do not continue an old agent, because a long context is slow.

## 1. Plan

Skip this step when `main` has the ticket and its test cases.

1. Select the size and give the reason. For Small work, do not write a ticket. Follow the Small rule in `CLAUDE.md`.
2. Ask all open questions now, in one list.
3. Write `docs/tickets/<number>-<name>.md` from `docs/tickets/TEMPLATE.md`. When it does not fit on one page, split it.
4. Write at most 15 test cases in `.claude/test-cases/<number>-<name>.md`, in the form of the other files. Put manual checks that cannot lose data in `open-manual-checks.md`.
5. For a Risky ticket, do the trial of step 2 before the approval.
6. After the approval, give the person the command that commits the plan to `main`. The worktree starts from `main`.

## 2. Trial, only for Risky

Start one `general-purpose` agent for at most 1 hour. It answers one question about the most difficult technical part, with throwaway code in a temporary folder outside the project. It reports yes or no, the proof and the recommended design. When the answer is no, change the plan with the person.

## 3. Start

1. Run `tools/ticket.py ready`. When the ticket is not in the list, tell the person what it waits for and stop. For a ticket that is `in-progress`, continue at the first open slice.
2. Ask one time: may the subagents make local commits on the branch of this ticket? Without this approval, stop.
3. Run `tools/worktree.sh start <number>`. It checks the limits and prints the path of the worktree. When it refuses, correct the plan. Do not go around it.

## 4. Build

Do the slices in order.

- **Normal:** start the `builder` agent in the mode `tests and code`.
- **Risky:** start the `tester` agent in the mode `tests`, and then the `builder` agent in the mode `code`.

After each slice, run its tests yourself with `swift test --filter`. Continue only when they pass.

Accept a new test case only for lost data, a crash, or a wrong result in normal use, and at most 5 for the ticket. Add it to the case file in the worktree with a `docs:` commit. Write all other ideas in `docs/BACKLOG.md` of the main folder.

When the builder reports a wrong test, compare the test with the ticket. When both are unclear, ask the person.

After the last slice, the proofs of the `snapshot` and `manual` cases are necessary. For Normal, the builder makes them. For Risky, the `tester` makes them in the mode `proof`. Then run these fast checks in the worktree, and not the full gate:

```text
tools/ticket.py code
tools/ticket.py limits <number>
tools/ticket.py cases <number>
```

Only cases with the result `person` can stay open here. In the main folder, run `tools/ticket.py set <number> review`.

## 5. Review and fix

1. Start one `reviewer` agent in the mode `full`. Give it the ticket and the path, not your opinion or the report of the builder.
2. Write its backlog list in `docs/BACKLOG.md`. When it has no serious defect, go to step 6.
3. For each serious defect, a failing test comes first, and then the code. The agents are the same as in step 4.
4. Start a new `reviewer` agent in the mode `fix`. Give it the serious defects and the commits of the fix.
5. When a defect is still there, or the fix caused a new serious defect, stop. Tell the person the cause in the design and give 2 options. Do not start another round without their decision.

## 6. Merge

1. Show the person what works now, the snapshots, the steps to try it, and the steps of each `person` case.
2. Write the result of each `person` case in the results file, and commit it with a message that starts with `test:`.
3. When `main` changed, run `tools/worktree.sh sync <number>`. Send conflicts to the builder.
4. Make sure that no other agent builds or runs tests. A busy Mac makes tests fail.
5. Ask the person to type `! tools/worktree.sh merge <number>`. It runs the full gate, merges and updates the progress. Do not run the gate before it. Never run the merge yourself, because it changes the protected branch `main`.
6. When the gate fails, run the failed test alone. Correct the cause, and ask for the merge again.
7. After the merge, ask the person to use the function for 5 minutes. Write each problem in `docs/BACKLOG.md`. Recommend `/clear` before the next ticket.

Never push.

## When to stop

| What you see | What you do |
|---|---|
| No result after half a day of agent work | Propose to merge the part that works, and a new ticket for the rest |
| More than 5 useful new cases | Put the others in the backlog, or propose to split the ticket |
| A test fails only sometimes | Run it alone. When it still fails sometimes, correct the cause before the merge |
| A hook blocks a commit | Tell the person at once. Do not go around the hook |
| An agent shows no progress for 20 minutes | Look at its progress, and start a new agent when it stopped |

## Brief for each subagent

```text
Ticket: docs/tickets/<file>
Size: <Normal or Risky>
Test cases: .claude/test-cases/<file>
Slice: <number and title>, or the whole ticket
Mode: <builder: tests and code, or code. tester: tests or proof. reviewer: full or fix>
Worktree: <full path>. Work only there. Do not use the main folder.
Commits: approved for the branch ticket/<number>
Known facts: <results of earlier steps that this step needs>
Right after you read the brief, call the savvy-progress `step` tool with your plan as `total` (3 to 8 steps) and `done: 0`. Call it again with the new `done` and a short `note` after each step.
```

Do not use the `isolation` parameter of the Agent tool. The worktree exists already.
