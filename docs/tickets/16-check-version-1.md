# 16: Check version 1

**What to build:** The person can trust version 1 with real Tasks. Each requirement in the plan has a proof.

**Blocked by:** 05: Show agent changes live, 06: Move and order tasks, 08: Navigate, find and filter tasks, 10: Keep history and solve conflicts, 13: Preview Markdown, 14: Connect agents to the board, 15: Show reminders

**Status:** todo

**Test cases:** [16-check-version-1](../../.claude/test-cases/16-check-version-1.md)

**Rules:** [CLAUDE.md](../../CLAUDE.md), [PLAN.md](../PLAN.md), [DESIGN.md](../DESIGN.md)

## Done when

- [ ] A Board with 2,000 Tasks opens in less than two seconds and scrolls without stops
- [ ] A real Agent finds the Board, creates a Task and starts it with only the guide
- [ ] A real conflict between a script and the person keeps both versions
- [ ] The person can add, move, edit and close a Task with only the keyboard and with VoiceOver
- [ ] All snapshots are compared with the prototype, and each remaining difference has a reason
- [ ] Each requirement in the plan has a test or a manual check
- [ ] A README explains the build, the data folder, the Agent setup and how to restore an old version
- [ ] All tests pass, and the installed app opens the real Central Folder

## Stages

Build the stages in order. In each stage the tester commits failing tests first, and the builder then makes them pass. Add the test case IDs to the names of the example tests.

### Stage 1: Final check with real use

**Files:**
- Create: `README.md`, `tools/make-large-board.sh`
- Modify: files that need a correction

**Interfaces:**
- Consumes: the complete app
- Produces: a checked version 1

- **Test the speed.** `tools/make-large-board.sh <folder>` writes 5 Projects with 400 Tasks each. Start the app with this folder as `APP_ROOT`. Expected: the board shows in less than 2 seconds, and scrolling stays smooth.
- **Test with a real Agent in a copy of the fixture.** Give Claude Code only the path of the folder and this request: `Create a task to fix the login page, then start it.` Expected: a valid file, the Status `In Progress`, and the card shows in the open app in less than 2 seconds.
- **Test a real conflict.** Type in a Description while a script changes the same Description. Expected: the conflict question shows, and both versions are in `git log -p`.
- **Test the accessibility.** Use only the keyboard to add a Task, move it, edit it and close it. Then do the same with VoiceOver. Test Reduce Motion and Increase Contrast.
- **Compare each snapshot with the prototype** in light and dark mode. Correct each difference, or write down why it stays.
- **Read the requirements R1 to R22 in `docs/PLAN.md`.** For each requirement, name the test or the manual check that proves it. Correct each gap.
- **Write `README.md`:** what the app is, how to build it, where the data is, how to connect an Agent, and how to restore an old version with git.
- **Run `swift test` and `./build.sh --install`.** Expected: PASS, and the app opens `~/ChhokBoard`.
