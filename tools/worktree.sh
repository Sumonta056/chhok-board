#!/bin/bash
set -euo pipefail
main="$(cd "$(git -C "$(dirname "$0")" rev-parse --path-format=absolute --git-common-dir)/.." && pwd)"
cd "$main"
action="${1:-}"
number="${2:-}"
tree="$main/.worktrees/$number"
branch="ticket/$number"
most_open=2

stop() { echo "error: $1" >&2; exit 1; }
clean() { [ -z "$(git -C "$1" status --porcelain)" ]; }

[[ "$number" =~ ^[0-9]{2}$ ]] || stop "use: tools/worktree.sh start|sync|merge <number>"
[ "$(git branch --show-current)" = main ] || stop "the main folder must be on the branch main"

case "$action" in
  start)
    git cat-file -e main:tools/check.sh 2>/dev/null || stop "commit the plan, the tickets and the tools to main first"
    [ ! -e "$tree" ] || stop "$tree exists"
    tools/ticket.py ready | grep -q "^$number " || stop "ticket $number cannot start now"
    tools/ticket.py limits "$number" || stop "correct the plan of ticket $number first"
    open="$(git worktree list --porcelain | grep -c "^worktree $main/.worktrees/" || true)"
    [ "$open" -lt "$most_open" ] || stop "$open tickets are open. Merge one first"
    git worktree add "$tree" -b "$branch" main
    [ ! -f logo.png ] || cp logo.png "$tree/logo.png"
    tools/ticket.py set "$number" in-progress
    echo "$tree"
    ;;
  sync)
    clean "$tree" || stop "commit the work in $tree first"
    git -C "$tree" merge --no-edit main
    ;;
  merge)
    clean "$tree" || stop "commit the work in $tree first"
    git diff --cached --quiet || stop "the main folder has staged changes"
    git merge-base --is-ancestor main "$branch" || stop "run tools/worktree.sh sync $number first"
    "$tree/tools/check.sh" "$number"
    clean "$tree" || stop "the gate changed files in $tree"
    title="$(sed -n '1s/^# [0-9]*: //p' docs/tickets/"$number"-*.md)"
    git merge --no-ff "$branch" -m "Merge ticket $number: $title"
    tools/ticket.py set "$number" done
    git add docs/tickets docs/PROGRESS.md docs/BACKLOG.md
    git commit -m "docs: mark ticket $number as done"
    git worktree remove "$tree"
    git branch -d "$branch"
    ;;
  *) stop "use: tools/worktree.sh start|sync|merge <number>" ;;
esac
