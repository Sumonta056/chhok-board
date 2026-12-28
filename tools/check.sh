#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
number="${1:?use: tools/check.sh <number>}"

echo "== code rules"
tools/ticket.py code

echo "== limits"
tools/ticket.py limits "$number"

echo "== test ownership"
bad=0
while read -r commit subject; do
  [ -n "$commit" ] || continue
  case "$subject" in test:*) continue ;; esac
  if git diff-tree --no-commit-id --name-only -r "$commit" | grep -q '^Tests/'; then
    echo "$commit changes Tests/, but its message does not start with test: ($subject)"
    bad=1
  fi
done <<< "$(git log --no-merges --format='%h %s' main..HEAD)"
[ "$bad" = 0 ] && echo "only test commits change Tests/"
[ "$bad" = 0 ]

echo "== build"
swift build --build-tests

echo "== tests"
SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH=8 swift test --skip-build

echo "== test cases"
tools/ticket.py cases "$number"

echo "gate passed for ticket $number"
