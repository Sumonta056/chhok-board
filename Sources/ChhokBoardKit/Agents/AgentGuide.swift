public enum AgentGuide {
    public static let exampleTask = """
        ---
        id: k7m2
        number: 7
        title: Restore a task from the Trash
        status: To Do
        priority: high
        tags: [Files]
        due: 2026-12-25
        remind: 09:00
        order: 1000
        checklist:
          - "[ ] Find the original folder"
          - "[x] Handle a folder that no longer exists"
        ---

        Put the file back in its **Project** folder.

        ![The dropped card](attachments/k7m2/drop-bug.png)

        """

    public static let exampleProject = """
        ---
        name: Chhok Board
        icon: board
        repository: ~/Projects/chhok-board
        statuses:
          - To Do | blue
          - In Progress | amber
          - Done | green | closed
        ---

        """

    public static let text = """
        # Agent Guide

        ## Rules

        1. This folder is the board. Each Project is a folder in it, and each Task is one Markdown file in the \
        folder of its Project. The file `project.md` describes the Project and is not a Task.
        2. To find the Project for a repository, compare the path of the repository with `repository` in each \
        `project.md`. The sign `~` is the home folder. If no path matches, ask the person which Project to use.
        3. To make a Task, write a new file `<id>.md` in the folder of the Project. The ID is letter, digit, letter, \
        digit, in lowercase, for example `k7m2`. Make sure that no file and no folder in `attachments` has this ID \
        yet. Only `title` is required.
        4. When you start a Task, set `status` to `In Progress`. Use only a Status from `project.md`, with exactly \
        the same name. If the Project has no `In Progress`, keep the Status and tell the person.
        5. Never move a Task to a Status that is marked `closed`. When the work is finished, write the result in the \
        Description. The person checks the work and closes the Task.
        6. Never delete a Task file or an Attachment.
        7. Read a file again directly before you change it, because the person can change it at the same time. Change \
        only the lines that you need. Keep unknown keys.
        8. Do not run git commands in this folder. The app keeps the history.
        9. Use only the keys and values below.

        ## Format

        Each file starts with a header between two `---` lines. Write each key one time, at the start of a line. Put \
        a text in double quotes when it contains `: ` or ` #`, or when it starts with a special character. \
        Inside the quotes, write `\\"` for a quote and `\\\\` for a backslash.

        ### Keys of a Task

        - `id`: the file name without `.md`. If they are different, the file name counts.
        - `number`: the number of the Task in its Project. The person says `Task 07` for `number: 7`. The app sets \
        it. Leave it out of a new Task, and never change it.
        - `title`: one line of text. Required.
        - `status`: the name of a Status from `project.md`. Without it, the Task is in the first Status.
        - `priority`: `urgent`, `high`, `normal`, `low` or `none`. Without it, the value is `none`.
        - `tags`: a list in brackets, for example `[Files, Design]`.
        - `due`: the Due Date as year-month-day, for example `2026-12-25`.
        - `remind`: the time of the Reminder on the Due Date, from `00:00` to `23:59`. Without it, the time is `09:00`.
        - `order`: a number for the position in the column. The smallest number is at the top. Leave it out of a new \
        Task, and the Task goes to the end.
        - `checklist`: one line for each Checklist Item. `[ ]` is open and `[x]` is done. Put each item in double quotes.

        The text below the header is the Description, in Markdown. Leave one empty line between them. The Attachments \
        of a Task are the files in `attachments/<id>/` in the folder of the Project.

        Example of a Task, `chhok-board/k7m2.md`:

        ```markdown
        \(exampleTask)```

        ### Keys of a Project

        - `name`: the name of the Project. Required.
        - `icon`: `board`, `pot`, `server`, `code`, `book`, `globe`, `phone`, `cart`, `leaf`, `home`, `flask` or `music`.
        - `repository`: the path of the Linked Repository.
        - `statuses`: one line for each Status, in the order of the columns. Each line has the name and a color, with \
        `|` between them. The colors are `blue`, `amber`, `green`, `purple`, `teal` and `pink`. A third part, \
        `closed`, marks a Status for finished Tasks. Without this key, the Statuses are the three in the example.

        Example of a Project, `chhok-board/project.md`:

        ```markdown
        \(exampleProject)```

        """

    public static func globalNote(root: String) -> String {
        let root = root.homeRelativePath
        return "My task board is in \(root). When I ask about tasks, read \(root)/AGENTS.md first. "
            + "Find the project whose repository path matches the current folder."
    }

    public static func repositoryNote(root: String, project: BoardProject) -> String {
        let root = root.homeRelativePath
        return "The tasks of this repository are in \(root)/\(project.id). "
            + "When I ask about tasks, read \(root)/AGENTS.md first."
    }
}
