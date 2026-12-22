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
  local scene="$1" root="$2" step mode file
  APP_ROOT="$root" APP_TODAY=2026-12-22 APP_SNAPSHOT="$output" APP_SCENE="$scene" \
    "$app" -ApplePersistenceIgnoreState YES -AppleLocale en_GB &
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
    echo "$file"
  done
}

fixture() {
  [ -d "Tests/Fixtures/$1" ] || { echo "Tests/Fixtures/$1 is missing" >&2; exit 1; }
  cp -R "Tests/Fixtures/$1" "$work/$1"
  shoot "$1" "$work/$1"
}

scene() {
  case "$1" in
    board|edge) fixture "$1" ;;
    new-project) cp -R Tests/Fixtures/board "$work/new-project"; shoot new-project "$work/new-project" ;;
    empty) mkdir "$work/empty"; shoot empty "$work/empty" ;;
    error) touch "$work/error"; shoot error "$work/error" ;;
    *) echo "no scene $1" >&2; exit 1 ;;
  esac
}

[ $# -gt 0 ] || set -- board edge empty error new-project
for name in "$@"; do scene "$name"; done
