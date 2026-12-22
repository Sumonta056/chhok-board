---
name: ticket
description: Build one Chhok Board ticket in its own worktree with separate tester, builder and reviewer subagents, up to a merge that the person runs.
argument-hint: <number>
disable-model-invocation: true
---

# Build one ticket

You are the coordinator. You do not write product code or tests. Read `CLAUDE.md`, `docs/PLAN.md`, the ticket and its test cases first.

## 1. Approve

1. Run `tools/ticket.py ready`. When the ticket is not in the list, tell the person what it waits for and stop. For a ticket that is `in-progress`, continue at the first stage without a commit.
2. Show the stages and the number of test cases. Ask one time: may the subagents make local commits on the branch of this ticket? Without this approval, stop.

## 2. Start

Run `tools/worktree.sh start <number>`. It prints the path of the worktree.

## 3. Build each stage

Do the stages of the ticket in order. For each stage:

1. Start the `tester` agent in the mode `tests`.
2. Read its proposed edge cases. Add the useful ones to the end of the test case file in the worktree, commit that file with a message that starts with `docs:`, and send the tester back to write them.
3. Start the `builder` agent.
4. Run the tests of the stage yourself. Continue only when they pass.

A stage without `auto` cases starts with the builder.

When the builder reports a wrong test, compare the test with the ticket. Send the tester to correct it, or tell the builder why it is right. When both sources are unclear, ask the person.

## 4. Prove and gate

1. Start the `tester` agent in the mode `proof`.
2. Run `tools/check.sh <number>` in the worktree. Only cases with the result `person` can stay open here.
3. In the main folder, run `tools/ticket.py set <number> review`.

## 5. Review

1. Start a new `reviewer` agent. Give it the ticket and the path, not your opinion or the report of the builder.
2. For each `must fix` defect, the tester writes a failing test and the builder fixes it. Then run the gate again.
3. Do this for at most 3 rounds. After round 3, show the open defects to the person.

## 6. Merge

1. Show the person the result: what works now, the open `minor` findings, the paths of the snapshots, and the steps of each `person` case.
2. Wait for the result of each `person` case. Write it in the results file and commit it with a message that starts with `test:`.
3. When `main` changed, run `tools/worktree.sh sync <number>`. Send conflicts to the builder.
4. Ask the person to type `! tools/worktree.sh merge <number>`. The command runs the gate, merges into `main`, and updates the progress. Never run it yourself, because it changes the protected branch `main`.
5. After the merge, show `docs/PROGRESS.md` and the tickets that can start now.

Never push.

## Brief for each subagent

```text
Ticket: docs/tickets/<file>
Test cases: .claude/test-cases/<file>
Stage: <number and title>, or the whole ticket
Mode: <tests or proof, only for the tester>
Worktree: <full path>. Work only there. Do not use the main folder.
Commits: approved for the branch ticket/<number>
Known facts: <results of earlier stages that this stage needs>
Right after you read the brief, call the savvy-progress `step` tool with your plan as `total` (3 to 8 steps) and `done: 0`. Call it again with the new `done` and a short `note` after each step.
```

Do not use the `isolation` parameter of the Agent tool. The worktree exists already.
