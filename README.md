# Chhok Board

A private project board for one person and their AI agents. It is a native macOS app, and all data is in plain Markdown files on your Mac. There is no cloud, no login and no team function.

## Why

Agents such as Claude Code and Codex work well with files. Most project boards keep their data in a cloud service or a database. Chhok Board keeps one Markdown file for each Task, so you and your Agents can use the same board with normal file tools.

## What it does

- Shows the Tasks of each Project as cards in To Do, In Progress and Done. You can change these Statuses.
- Moves and orders Tasks by drag or by keyboard.
- Shows the open Tasks of all Projects in one view, with search and filters.
- Stores a Priority, Tags, a Due Date with a Reminder, Checklist Items, Attachments and a Markdown Description.
- Puts a pasted screenshot directly into the Description.
- Shows a change of an Agent on the board without a restart.
- Merges changes to different fields, and asks when you and an Agent changed the same field.
- Keeps a local git history of the board.

## Build the app

You need macOS 26 or later, and Swift 6.2 or later from Xcode or its Command Line Tools. The app uses no third-party packages.

```sh
git clone https://github.com/Sumonta056/chhok-board.git
cd chhok-board
./build.sh --install
```

The last command builds the app, copies it to `~/Applications/Chhok Board.app` and opens it. If an old copy from that place is open, the command closes it first. Run it again to update the app.

`./build.sh` without the option only builds the app. The result is `.build/Chhok Board.app`. The repository does not contain the logo, so your app has the default icon.

## Where the data is

All data is in the Central Folder, `~/ChhokBoard`. The app makes it at the first start.

```text
~/ChhokBoard/
  AGENTS.md                            the Agent Guide
  CLAUDE.md                            leads Claude Code to the Agent Guide
  .git/                                the history
  chhok-board/                         one folder for each Project
    project.md                         the name, icon, Linked Repository and Statuses
    k7m2.md                            one file for each Task
    attachments/k7m2/drop-bug.png      the Attachments of the Task k7m2
```

The file name of a Task is its ID. A Task file looks like this, and only `title` is required:

```markdown
---
id: k7m2
title: Restore a task from the Trash
status: In Progress
priority: high
tags: [Files]
due: 2026-12-23
---

Put the file back in its **Project** folder.
```

The Agent Guide in `~/ChhokBoard/AGENTS.md` explains each key. You can change the files with a text editor while the app is open. Do not change `AGENTS.md` and `CLAUDE.md` in the Central Folder, because the app writes its own text again.

The history is in the same folder as the Tasks. It is not a backup. To keep your data safe from a broken disk, include `~/ChhokBoard` in your backup.

## Connect an Agent

1. Open **Chhok Board > Settings…** and select **Agents**.
2. Read the note. It tells an Agent where the board is.
3. Click **Add note** next to `~/.claude/CLAUDE.md` for Claude Code, or next to `~/.codex/AGENTS.md` for Codex. The app changes only its own note in the file. **Remove note** takes it out again.
4. Open a Project, open **Project settings**, and choose the folder with your code as the **Linked repository**. An Agent that works in this folder then finds the correct Project.
5. Start the Agent in the Linked Repository and ask, for example: `Create a task to fix the login page, then start it.` The card shows on the board.

**Project settings** also has an **Agent note** for one Linked Repository. Use it when you do not want the note for all folders. It changes `AGENTS.md` or `CLAUDE.md` in the repository, so your team can see it in git.

For a different Agent, tell it to read `~/ChhokBoard/AGENTS.md` first.

An Agent can create and change Tasks and move them to In Progress. The Agent Guide tells it not to delete or close a Task. You check the work and close the Task.

## Restore an old version

The app saves the board in a local git history some seconds after the last change, and about one time each minute while changes go on. The history needs git from Xcode or its Command Line Tools.

If you moved a Task to the Trash, first try the easy way: click **Undo** in the message, or put the file back from the Trash in Finder. Use the steps below for an old text, or when the file is no longer in the Trash. The app can stay open.

1. **Prepare the app.** Open it if it is closed. Close the panel of the Task, and wait ten seconds. The app then saves your last changes in the history, so you can also go back to them.

2. **Open the Terminal app** and go to the Central Folder:

   ```sh
   cd ~/ChhokBoard
   ```

3. **Find the file.** Replace `login page` with some words from the title or the Description. Use the same capital letters. This also finds a Task that is no longer in the folder:

   ```sh
   git --no-pager log --all --format= --name-only -S 'login page' -- '*.md' | sort -u
   ```

   Each line is a file, for example `chhok-board/k7m2.md`. Here `chhok-board` is the folder of the Project, and `k7m2` is the ID of the Task.

4. **Put both names in the Terminal.** Use your own names:

   ```sh
   project=chhok-board
   id=k7m2
   ```

5. **Show the versions,** with the newest version at the top:

   ```sh
   git --no-pager log --all --date=local --format='%n%h  %ad  %s' --name-status -- "$project/$id.md"
   ```

   Each version starts with its number, for example `b8a5935`, and the date. The letter `A` below it means that the file was added, `M` that it was changed, and `D` that it was removed. A version with `D` has no text. For a removed Task, use the version directly below the one with `D`.

6. **Choose a version and read it.** Use the number from your list:

   ```sh
   version=b8a5935
   git --no-pager show "$version:$project/$id.md"
   ```

   If it is not the correct text, do this step again with a different number.

7. **Restore the Task:**

   ```sh
   git restore --source "$version" -- "$project/$id.md"
   ```

   The command shows no message when it works. The old version replaces the current file, and the card changes in the open app.

8. **Restore the Attachments,** if a file is missing. Files that you added later stay:

   ```sh
   git restore --overlay --source "$version" -- "$project/attachments/$id"
   ```

   The message `did not match any file(s) known to git` means that this version has no Attachments.

After some seconds, the app saves the restored version as a new version. Nothing is removed from the history. To take the restore back, do the steps again and choose the version that you had before.

- **The Status:** The old version also has the old Status, position and Checklist Items. If the Project no longer has this Status, the card is in the first column with a notice.
- **A conflict:** If you changed the Task during the restore, the app can ask you which version to keep.
- **The message `index.lock`:** The app used git at the same moment. Wait some seconds and run the command again.
- **A Project file:** Use `id=project` to restore the name, the Linked Repository and the Statuses of a Project. Without a `project.md` file, the app does not show the Project.

## Documents

| Document | Content |
|---|---|
| [Plan](docs/PLAN.md) | Requirements, file format, waves and pipeline |
| [Design](docs/DESIGN.md) | Colors, type, layout and behavior |
| [Prototype](docs/prototype/index.html) | The approved design in one file. Open it in a browser |
| [Glossary](GLOSSARY.md) | The words of the project and all decisions |
| [Tickets](docs/tickets/) | The work, in 16 tickets |
| [Progress](docs/PROGRESS.md) | The state of the work |
| [Test cases](.claude/test-cases/) | The cases that need a proof |

## Development

[CLAUDE.md](CLAUDE.md) has the rules and the commands. `swift test` runs all tests, and `tools/snap.sh` makes pictures of the built app.

To start the built app with different data, set `APP_ROOT`. The app then does not touch `~/ChhokBoard`, and it keeps no history. This example makes a board with 2,000 Tasks:

```sh
./build.sh
tools/make-large-board.sh /tmp/large-board
APP_ROOT=/tmp/large-board ".build/Chhok Board.app/Contents/MacOS/ChhokBoard"
```

## Licence

This repository has no licence yet. You can read the code, but you do not have permission to reuse it.
