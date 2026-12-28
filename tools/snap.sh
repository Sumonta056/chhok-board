#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

app=".build/Chhok Board.app/Contents/MacOS/ChhokBoard"
[ -x "$app" ] || { echo "run ./build.sh first" >&2; exit 1; }

temporary="${TMPDIR:-/tmp}"
output="$(mktemp -d "${temporary%/}/chhokboard-snap.XXXXXX")"
work="$(mktemp -d "${temporary%/}/chhokboard-root.XXXXXX")"
running=""
finish() {
  [ -z "$running" ] || kill -9 "$running" 2> /dev/null || true
  rm -rf "$work"
}
trap finish EXIT

shoot() {
  local scene="$1" root="$2" expanded="${3:-false}" width="${4:-1472}" step mode file pixels
  APP_ROOT="$root" APP_TODAY=2026-12-22 APP_SNAPSHOT="$output" APP_SCENE="$scene" APP_WIDTH="$width" \
    "$app" -ApplePersistenceIgnoreState YES -AppleLocale en_GB -sidebarExpanded "<$expanded/>" &
  running=$!
  for ((step = 0; step < 300; step++)); do
    kill -0 "$running" 2> /dev/null || break
    sleep 0.1
  done
  if kill -0 "$running" 2> /dev/null; then
    echo "$scene: the app did not close in 30 seconds" >&2
    exit 1
  fi
  if ! wait "$running"; then
    running=""
    echo "$scene: the app stopped with an error" >&2
    exit 1
  fi
  running=""
  for mode in light dark; do
    file="$output/$scene-$mode.png"
    [ -s "$file" ] || { echo "$file is missing" >&2; exit 1; }
    pixels="$(sips -g pixelWidth -g pixelHeight "$file" | awk '/pixel/ { printf "%s ", $2 }')"
    if [ "$pixels" != "$((width * 2)) 1832 " ]; then
      rm "$file"
      echo "$scene-$mode: the picture has ${pixels}pixels, not $((width * 2)) 1832" >&2
      exit 1
    fi
    echo "$file"
  done
}

fixture() {
  [ -d "Tests/Fixtures/$1" ] || { echo "Tests/Fixtures/$1 is missing" >&2; exit 1; }
  cp -R "Tests/Fixtures/$1" "$work/$1"
  shoot "$1" "$work/$1"
}

sidebar() {
  local scene="$1" expanded="$2" count="$3" root="$work/$1" number
  cp -R Tests/Fixtures/board "$root"
  mkdir "$root/long-name"
  printf -- '---\nname: %s\nicon: book\n---\n' "A Project with a very long name that does not fit" > "$root/long-name/project.md"
  for ((number = 1; number <= count; number++)); do
    mkdir "$root/project-$number"
    printf -- '---\nname: Project %02d\nicon: leaf\n---\n' "$number" > "$root/project-$number/project.md"
  done
  shoot "$scene" "$root" "$expanded"
}

problems() {
  local scene="$1" expanded="$2" count="$3" root="$work/$1"
  cp -R Tests/Fixtures/board "$root"
  printf -- '---\ntitle: Hal' > "$root/home-server/n4c8.md"
  if [ "$count" = 3 ]; then
    printf -- '---\nicon: pot\n---\n' > "$root/recipe-notes/project.md"
    printf 'Buy new filters\n' > "$root/home-server/a-file-with-a-very-long-name-from-an-agent-that-needs-two-lines.md"
  fi
  shoot "$scene" "$root" "$expanded"
}

unknown() {
  local root="$work/$1"
  cp -R Tests/Fixtures/board "$root"
  printf -- '---\ntitle: Check the new build\nstatus: Waiting for review\n---\n' > "$root/chhok-board/q3v7.md"
  shoot "$1" "$root"
}

view() {
  local scene="$1" width="${2:-1472}" root="$work/$1"
  cp -R Tests/Fixtures/board "$root"
  shoot "$scene" "$root" false "$width"
}

calendar() {
  local scene="$1" width="${2:-1472}" root="$work/$1" number
  cp -R Tests/Fixtures/board "$root"
  for ((number = 1; number <= 7; number++)); do
    printf -- '---\ntitle: Task number %s with a long title\nstatus: To Do\ndue: 2026-12-29\n---\n' "$number" > "$root/chhok-board/c${number}d1.md"
  done
  printf -- '---\ntitle: Publish version 1\nstatus: Done\ndue: 2026-12-18\n---\n' > "$root/chhok-board/e1f1.md"
  shoot "$scene" "$root" false "$width"
}

long() {
  local scene="$1" width="$2" root="$work/$1"
  mkdir -p "$root/long-name"
  printf -- '---\nname: %s\nicon: book\nrepository: ~/Projects/%s\n---\n' "A Project with a very long name that does not fit" "a-folder-with-a-very-long-name-that-does-not-fit" > "$root/long-name/project.md"
  shoot "$scene" "$root" false "$width"
}

tag() {
  local scene="$1" width="$2" root="$work/$1"
  mkdir -p "$root/website-relaunch"
  printf -- '---\nname: Website relaunch\nicon: book\nrepository: ~/Projects/site\n---\n' > "$root/website-relaunch/project.md"
  printf -- '---\ntitle: Collect the answers\nstatus: To Do\ntags: [customer-feedback-round-2]\n---\n' > "$root/website-relaunch/a2b3.md"
  shoot "$scene" "$root" false "$width"
}

task() {
  local scene="$1" root="$work/$1"
  mkdir -p "$root/website-relaunch"
  printf -- '---\nname: Website relaunch\nicon: book\n---\n' > "$root/website-relaunch/project.md"
  printf -- '---\ntitle: %s\nstatus: To Do\ntags: [%s]\n---\n' \
    "A task with a very long title that needs more than two lines in the panel, because it says which page is wrong, what the visitor sees and which browsers have the problem" \
    "Accessibility, Analytics, Backend, Checkout, Customer feedback, Design, Documentation, Frontend, Performance, Release 2, Security, Translation" > "$root/website-relaunch/a2b3.md"
  shoot "$scene" "$root" false
}

settings() {
  local scene="$1" repository="${2:-/Users/Shared}" root="$work/$1"
  cp -R Tests/Fixtures/board "$root"
  printf -- '---\nname: Chhok Board\nicon: board\nrepository: %s\nstatuses:\n  - To Do | blue\n  - In Progress | amber\n  - Done | green | closed\n---\n' "$repository" > "$root/chhok-board/project.md"
  shoot "$scene" "$root"
}

attachments() {
  local scene="$1" root="$work/$1" folder
  cp -R Tests/Fixtures/board "$root"
  cat > "$root/chhok-board/w3f6.md" <<'END'
---
title: Card jumps to the top after a drop
status: In Progress
priority: high
tags: [Bug, Board]
order: 1000
checklist:
  - "[x] Record the bug"
  - "[ ] Save the order before the board reloads, and check with a very long checklist item that the text goes to a second and a third line and nothing of it is cut off at the end of the panel"
  - "[ ] বাংলা লেখা ঠিক আছে কি না দেখো"
  - "[x] ALongWordWithoutASpaceThatIsWiderThanThePanelALongWordWithoutASpaceThatIsWiderThanThePanelALongWordWithoutASpace"
---

Drop a card between two others.
END
  folder="$root/chhok-board/attachments/w3f6"
  case "$scene" in
    attachments-none) rm -r "$folder" ;;
    attachments-many)
      cp "$folder/drop-bug.png" "$folder/ছবি.png"
      cp "$folder/drop-bug.png" "$folder/A-very-long-name-of-a-screenshot-from-an-agent-that-does-not-fit-below-the-picture.png"
      for name in plan.pdf README run.command broken.png; do echo x > "$folder/$name"; done
      ;;
  esac
  shoot "$scene" "$root"
}

preview() {
  local scene="$1" width="${2:-1472}" root="$work/$1" file="$work/$1/chhok-board/w3f6.md"
  cp -R Tests/Fixtures/board "$root"
  printf -- '---\ntitle: Card jumps to the top after a drop\nstatus: In Progress\npriority: high\ntags: [Bug, Board]\norder: 1000\n---\n\n' > "$file"
  case "$scene" in
    preview|preview-end|write) sed 's/=/#/g' >> "$file" <<'END' ;;
= What happens
A card moves to the **top**, *not* to its ~~old~~ place. See `BoardView.swift` and [the guide](https://example.com/guide).
The second line stays below the first. বাংলা লেখা

![The dropped card](attachments/w3f6/drop-bug.png)

![Lost](attachments/w3f6/missing.png)

== Steps
9. Open a board
10. Drag a card
    - Between two others
      - Slowly

        A second paragraph
    - At the end

=== Result
| Place | Expected | Count |
| --- | :---: | ---: |
| First | **First** | 1 |
| Middle | ~~Middle~~ First | 12 |

> The order is correct after a second drop.
> > A quote in a quote
> - With a list

```swift
tasks.move(fromOffsets: source, toOffsets: target)
store.save(tasks)
```

---
- [x] Find the cause
- [ ] Save `order` before the board reloads, and check with a long item that the text goes to a second line
  - [ ] Test with 200 cards
END
    *) cat >> "$file" <<'END' ;;
The table and the code are wider than the panel.

| Drop position | Expected | Result in the last version | Result in this version | Browser | Person | Date of the test | What to do next |
| --- | --- | --- | :---: | --- | --- | ---: | --- |
| First | First | First | OK | Safari on macOS 26 | Person | 2026-12-21 | Nothing |
| Middle | Middle | First | ~~Middle~~ First | Safari on macOS 26 | Agent | 2026-12-22 | Read the order again after each write, and test a move between two columns with a filter |

```swift
let position = BoardOrder.place(card.id, before: target?.id, in: column.filter { $0.status == status && $0.id != card.id }, step: 1000)
save(position)
```

AVeryLongWordWithoutASpaceThatIsWiderThanThePanelAVeryLongWordWithoutASpaceThatIsWiderThanThePanel

- [ ] Save the order
END
  esac
  shoot "$scene" "$root" false "$width"
}

agents() {
  local scene="$1" root="$work/$1" note file
  cp -R Tests/Fixtures/board "$root"
  mkdir -p "$root/.home/.claude" "$root/.home/.codex"
  note="My task board is in $root. When I ask about tasks, read $root/AGENTS.md first. Find the project whose repository path matches the current folder."
  [ "$scene" = settings-agents-note ] || note="My task board is in a different folder."
  for file in "$root/.home/.claude/CLAUDE.md" "$root/.home/.codex/AGENTS.md"; do
    printf '# My rules\n\n<!-- chhok-board:start -->\n%s\n<!-- chhok-board:end -->\n' "$note" > "$file"
  done
  shoot "$scene" "$root"
}

scene() {
  case "$1" in
    board|edge) fixture "$1" ;;
    new-project|quick-add) cp -R Tests/Fixtures/board "$work/$1"; shoot "$1" "$work/$1" ;;
    empty) mkdir "$work/empty"; shoot empty "$work/empty" ;;
    error) touch "$work/error"; shoot error "$work/error" ;;
    sidebar) sidebar sidebar true 0 ;;
    projects) sidebar projects true 30 ;;
    projects-collapsed) sidebar projects-collapsed false 30 ;;
    problem) problems problem true 1 ;;
    problem-collapsed) problems problem-collapsed false 1 ;;
    problems) problems problems true 3 ;;
    problems-collapsed) problems problems-collapsed false 3 ;;
    problem-list) problems problem-list true 3 ;;
    problem-list-collapsed) problems problem-list-collapsed false 3 ;;
    unknown-status) unknown unknown-status ;;
    all|filter|no-result|task|all-broken|folder-gone|folder-gone-edit|drag|drag-end|drag-search) view "$1" ;;
    icon-picker|add-status|day-picker|time-picker) view "$1" ;;
    calendar|calendar-task|calendar-drag|calendar-add) calendar "$1" ;;
    calendar-narrow) calendar "$1" 900 ;;
    project-settings)
      settings project-settings
      settings project-settings-missing "~/Projects/a-folder-that-does-not-exist"
      settings project-settings-remove
      for name in empty duplicate character last-open last-closed; do settings "project-settings-$name"; done
      ;;
    trash|trash-failed|reminders-off) view "$1" ;;
    attachments-none|attachments-one|attachments-many) attachments "$1" ;;
    preview|preview-end|preview-wide|write) preview "$1" ;;
    preview-narrow) preview preview-narrow 900 ;;
    preview-conflict) view preview-conflict ;;
    settings-agents|settings-general) view "$1" ;;
    settings-agents-note|settings-agents-different) agents "$1" ;;
    trash-narrow) view trash-narrow 632 ;;
    conflict|conflict-fields|conflict-panel|conflict-long) view "$1" ;;
    conflict-narrow) view conflict-narrow 900 ;;
    drag-empty)
      cp -R Tests/Fixtures/board "$work/drag-empty"
      sed -i '' 's/^status: In Progress$/status: Done/' "$work"/drag-empty/chhok-board/*.md
      shoot drag-empty "$work/drag-empty"
      ;;
    task-narrow) view task-narrow 900 ;;
    task-long) task task-long ;;
    narrow-tag) tag narrow-tag 872 ;;
    narrow)
      view narrow-800 792
      view narrow-600 632
      view narrow-320 392
      view all-narrow 632
      long narrow-long 720
      ;;
    *) echo "no scene $1" >&2; exit 1 ;;
  esac
}

[ $# -gt 0 ] || set -- board edge empty error new-project quick-add sidebar projects projects-collapsed problem problem-collapsed problems problems-collapsed problem-list problem-list-collapsed unknown-status all-broken folder-gone folder-gone-edit all filter no-result narrow narrow-tag task task-narrow task-long icon-picker add-status day-picker time-picker calendar calendar-task calendar-drag calendar-add calendar-narrow project-settings drag drag-end drag-empty drag-search trash trash-failed trash-narrow reminders-off attachments-none attachments-one attachments-many preview preview-end preview-wide preview-narrow preview-conflict write settings-agents settings-agents-note settings-agents-different settings-general conflict conflict-fields conflict-panel conflict-long conflict-narrow
for name in "$@"; do scene "$name"; done
