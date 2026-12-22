# Test cases

One file for each ticket. Every case needs a proof before the ticket can merge. `tools/ticket.py cases 04` checks this.

| Proof | What is necessary |
|---|---|
| `auto` | A Swift test with the ID in its display name: `@Test("T04-03 Equal changes are no conflict")`. One test can name two or more IDs |
| `snapshot` | A person or an agent looked at the PNG files in light and dark mode and wrote a result |
| `manual` | A person or an agent did the steps in the running app and wrote a result |

Write the results of `snapshot` and `manual` cases in `results/<number>.md`:

```markdown
| ID | Result | Date | Proof |
|---|---|---|---|
| T04-23 | pass | 2026-12-23 | task-light.png and task-dark.png are the same as the prototype |
| T04-28 | person | 2026-12-23 | An agent cannot do this step. Steps: ... |
```

- The results are `pass`, `fail` and `person`. `person` means that the person must do the check before the merge.
- Never write `pass` for a check that you did not do.
- When you find a new edge case, add a row at the end of the file. Do not change old IDs.
