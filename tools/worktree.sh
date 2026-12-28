#!/bin/bash
set -euo pipefail
main="$(cd "$(git -C "$(dirname "$0")" rev-parse --path-format=absolute --git-common-dir)/.." && pwd)"
cd "$main"
action="${1:-}"
name="${2:-}"
tree="$main/.worktrees/$name"
branch="task/$name"
most_open=2

stop() { echo "error: $1" >&2; exit 1; }
clean() { [ -z "$(git -C "$1" status --porcelain)" ]; }

[[ "$name" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] || stop "use: tools/worktree.sh start|sync|merge <name>, for example 04-adjustable-sidebar"
[ "$(git branch --show-current)" = main ] || stop "the main folder must be on the branch main"

case "$action" in
  start)
    [ ! -e "$tree" ] || stop "$tree exists"
    open="$(git worktree list --porcelain | grep -c "^worktree $main/.worktrees/" || true)"
    [ "$open" -lt "$most_open" ] || stop "$open worktrees are open. Merge one first"
    git worktree add "$tree" -b "$branch" main
    [ ! -f logo.png ] || cp logo.png "$tree/logo.png"
    echo "$tree"
    ;;
  sync)
    clean "$tree" || stop "commit the work in $tree first"
    git -C "$tree" merge --no-edit main
    ;;
  merge)
    clean "$tree" || stop "commit the work in $tree first"
    git diff --cached --quiet || stop "the main folder has staged changes"
    git merge-base --is-ancestor main "$branch" || stop "run tools/worktree.sh sync $name first"
    "$tree/tools/check.sh"
    clean "$tree" || stop "the gate changed files in $tree"
    git merge --no-ff "$branch" -m "Merge branch '$branch'"
    git worktree remove "$tree"
    git branch -d "$branch"
    ;;
  *) stop "use: tools/worktree.sh start|sync|merge <name>" ;;
esac
