---
name: task
description: Read, add, start and update tasks on the person's Chhok Board (~/ChhokBoard). Use when the person gives a task number such as 01, "Task : 01", chhok-board/01, or an ID such as a1e5, asks what is on the board or what to do next, says "add a task", "put this on the board", "work on task X" or "update the task", or wants the result of finished work in a task.
argument-hint: "[task number, or the text of a new task]"
---

# Chhok Board tasks

Each task is one Markdown file. The person sees a number for each task, for example `Task : 07`. Each project has its own count, and the header of the file has the line `number: 7`. The file name is the ID. `~/ChhokBoard/AGENTS.md` has all rules and the file format. Read it before the first change of a session. When it differs from this skill, it wins.

The script is `${CLAUDE_PLUGIN_ROOT}/scripts/board.py`. It finds the project from the current folder.

Request: $ARGUMENTS

## Select the action

| Request | Action |
|---|---|
| Nothing | List the open tasks, and ask which one to start |
| A task number or ID | Work on the task |
| Text, or "add a task" | Add a task |
| "Update the task" | Write the result |

## List

```bash
python3 -I "${CLAUDE_PLUGIN_ROOT}/scripts/board.py" list
```

When no project is linked to the folder, ask the person which project to use. Then add `--project <folder name>`.

## Add a task

```bash
python3 -I "${CLAUDE_PLUGIN_ROOT}/scripts/board.py" add "Title" --priority high --tag Bug --due 2026-12-25 --item "First step" --description <<'TASK_TEXT'
The description, in Markdown.
TASK_TEXT
```

Only the title is required. Leave out `--description` when there is no text. Do not invent a priority, a tag or a due date. Tell the person the number that the script prints.

## Work on a task

1. Run `python3 -I "${CLAUDE_PLUGIN_ROOT}/scripts/board.py" start <number>`. It takes `07`, `chhok-board/07` or an ID. It sets the status to In Progress and prints the path.
2. Read the file and its images in `attachments/<ID>/`.
3. If the description is empty or not clear, ask the person before you start.
4. Do the work with the rules of the repository. A task on the board does not approve a commit, a push or a delete.
5. Write the result.

## Write the result

1. Read the file again directly before the edit, because the person can change it at the same time.
2. Add the result to the description. Keep the text of the person and all keys of the header.
3. Tick only the checklist items that are really done.
4. Keep the task in its status. Only the person moves a task to a closed status.

Never delete a task or an attachment, and never run git in `~/ChhokBoard`.
