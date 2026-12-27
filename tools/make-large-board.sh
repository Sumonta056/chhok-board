#!/bin/bash
set -euo pipefail

folder="${1:-}"
[ $# = 1 ] && [ -n "$folder" ] || { echo "use: tools/make-large-board.sh <folder>" >&2; exit 1; }
[ "${folder:0:1}" = / ] || folder="./$folder"
mkdir -p "$folder"
items="$(ls -A "$folder/")"
[ -z "$items" ] || { echo "$folder has files. Choose an empty or a new folder" >&2; exit 1; }
cd "$folder"

letters=abcdefghijklmnopqrstuvwxyz
icons=(board pot server code book)
statuses=("To Do" "In Progress" "Done")
priorities=(urgent high normal low none)

for project in 1 2 3 4 5; do
  mkdir "project-$project"
  printf '%s\n' \
    "---" "name: Large Project $project" "icon: ${icons[project - 1]}" "statuses:" \
    "  - To Do | blue" "  - In Progress | amber" "  - Done | green | closed" "---" > "project-$project/project.md"
  for ((number = 0; number < 400; number++)); do
    id="${letters:number / 260:1}$((number / 26 % 10))${letters:number % 26:1}$((number % 10))"
    status="${statuses[number % 3]}"
    [ "$project" != 1 ] || status="To Do"
    printf -v due '2026-12-%02d' "$((number % 28 + 1))"
    printf '%s\n' \
      "---" "id: $id" "title: Task $((number + 1)) of Large Project $project" "status: $status" \
      "priority: ${priorities[number % 5]}" "tags: [Files, Design]" "due: $due" "order: $(((number + 1) * 1000))" \
      "checklist:" '  - "[x] Read the file"' '  - "[ ] Show the card"' "---" "" \
      "This is Task $((number + 1)) of a **large board** that tests the speed." "" \
      "- The first line of a list" "- The second line of a list" "" \
      "A real Task has a longer Description, so this one has more than one paragraph too." > "project-$project/$id.md"
  done
done
echo "wrote 5 Projects with 400 Tasks each in $PWD"
