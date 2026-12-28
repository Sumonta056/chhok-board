---
name: ticket
description: Plan or build one Normal or Risky task of the Chhok Board project in its own worktree, with one review, up to a merge that the person runs.
argument-hint: <task number or idea>
disable-model-invocation: true
---

# Build one task

You are the coordinator. You do not write product code or tests. Read `CLAUDE.md` first. It says how to select the size. The task is on the board, in the project `Chhok Board`. Use the skill `chhok:task` to read it, add it, start it and write in it.

The first line of each message to the person says what they must do, or "Nothing to do".

Start a new agent for each step. Do not continue an old agent, because a long context is slow.

## 1. Plan

Skip this step when the description of the task has an approved plan with test cases.

1. Select the size and give the reason. For Small work, stop here and follow the Small rule in `CLAUDE.md`.
2. Ask all open questions now, in one list.
3. For an idea without a task, add the task.
4. Write the plan in the description of the task, below the text of the person: `Size`, `Files`, `Slices`, `Test cases` and `Done when`. Write at most 15 test cases, and mark each one `auto`, `snapshot` or `manual`. When the plan does not fit on one page, propose to split the task.
5. For a Risky task, do the trial of step 2 before the approval.
6. Ask the person to approve the plan. Then write `Plan approved` and the date in the description.

## 2. Trial, only for Risky

Start one `general-purpose` agent for at most 1 hour. It answers one question about the most difficult technical part, with throwaway code in a temporary folder outside the project. It reports yes or no, the proof and the recommended design. When the answer is no, change the plan with the person.

## 3. Start

1. Set the task to In Progress. For a task that has a worktree already, continue at the first open slice.
2. Ask one time: may the subagents make local commits on the branch of this task? Without this approval, stop.
3. Run `tools/worktree.sh start <name>`. The name is the task number and a short title, for example `04-sidebar`. It prints the path of the worktree. When it refuses, correct the cause. Do not go around it.

## 4. Build

Do the slices in order.

- **Normal:** start the `builder` agent in the mode `tests and code`.
- **Risky:** start the `tester` agent in the mode `tests`, and then the `builder` agent in the mode `code`.

After each slice, run its tests yourself with `swift test --filter`. Continue only when they pass.

Accept a new test case only for lost data, a crash, or a wrong result in normal use, and at most 5 for the task. Add it to the description. Keep all other ideas in one list for step 6.

When the builder reports a wrong test, compare the test with the plan. When both are unclear, ask the person.

After the last slice, the proofs of the `snapshot` and `manual` cases are necessary. For Normal, the builder makes them. For Risky, the `tester` makes them in the mode `proof`. Compare the list of test cases with the tests and the proofs yourself, because no tool does this. Then run `tools/check-code.py` in the worktree, and not the full gate.

Only cases with the result `person` can stay open here.

## 5. Review and fix

1. Start one `reviewer` agent in the mode `full`. Give it the task and the path, not your opinion or the report of the builder.
2. Add its other findings to the list of ideas. When it has no serious defect, go to step 6.
3. For each serious defect, a failing test comes first, and then the code. The agents are the same as in step 4.
4. Start a new `reviewer` agent in the mode `fix`. Give it the serious defects and the commits of the fix.
5. When a defect is still there, or the fix caused a new serious defect, stop. Tell the person the cause in the design and give 2 options. Do not start another round without their decision.

## 6. Merge

1. Show the person what works now, the snapshots, the steps to try it, and the steps of each `person` case.
2. When `main` changed, run `tools/worktree.sh sync <name>`. Send conflicts to the builder.
3. Make sure that no other agent builds or runs tests. A busy Mac makes tests fail.
4. Ask the person to type `! tools/worktree.sh merge <name>`. It runs the full gate and merges. Do not run the gate before it. Never run the merge yourself, because it changes the protected branch `main`.
5. When the gate fails, run the failed test alone. Correct the cause, and ask for the merge again.
6. After the merge, write the result in the description of the task. Only the person closes it.
7. Ask the person to use the function for 5 minutes. Show the list of ideas and problems, and add a task for each one that they choose. Recommend `/clear` before the next task.

Never push.

## When to stop

| What you see | What you do |
|---|---|
| No result after half a day of agent work | Propose to merge the part that works, and a new task for the rest |
| More than 5 useful new cases | Put the others in the list of ideas, or propose to split the task |
| A test fails only sometimes | Run it alone. When it still fails sometimes, correct the cause before the merge |
| A hook blocks a commit | Tell the person at once. Do not go around the hook |
| An agent shows no progress for 20 minutes | Look at its progress, and start a new agent when it stopped |

## Brief for each subagent

```text
Task: <number and title>
Plan: <the full text of the plan, with its test cases>
Size: <Normal or Risky>
Slice: <number and title>, or the whole task
Mode: <builder: tests and code, or code. tester: tests or proof. reviewer: full or fix>
Worktree: <full path>. Work only there. Do not use the main folder or `~/ChhokBoard`.
Commits: approved for the branch task/<name>
Known facts: <results of earlier steps that this step needs>
Right after you read the brief, call the savvy-progress `step` tool with your plan as `total` (3 to 8 steps) and `done: 0`. Call it again with the new `done` and a short `note` after each step.
```

Do not use the `isolation` parameter of the Agent tool. The worktree exists already.
