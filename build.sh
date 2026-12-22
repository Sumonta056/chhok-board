#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

install=no
case "${1:-}" in
  "") ;;
  --install) install=yes ;;
  *) echo "use: ./build.sh [--install]" >&2; exit 1 ;;
esac

swift build -c release
binary="$(swift build -c release --show-bin-path)/ChhokBoard"

app=".build/Chhok Board.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/ChhokBoard"
cp Info.plist "$app/Contents/Info.plist"
if [ -f logo.png ]; then
  tools/make-icon.sh "$app/Contents/Resources/AppIcon.icns"
  cp logo.png "$app/Contents/Resources/logo.png"
else
  echo "logo.png is missing, so the app uses the default icon"
fi
xattr -cr "$app"
codesign --force --sign - "$app"
echo "built $PWD/$app"

[ "$install" = yes ] || exit 0

installed="$HOME/Applications/Chhok Board.app"
next="$HOME/Applications/.Chhok Board.next.app"
mkdir -p "$HOME/Applications"
rm -rf "$next"
ditto "$app" "$next"

osascript -l JavaScript - "$installed" <<'JS'
ObjC.import("AppKit")
ObjC.bindFunction("kill", ["int", ["int", "int"]])
function run([path]) {
  const all = $.NSRunningApplication.runningApplicationsWithBundleIdentifier("local.chhokboard.app").js
  const old = all.filter(app => app.bundleURL.path.js === path)
  old.forEach(app => app.terminate)
  for (let step = 0; step < 100 && old.some(app => $.kill(app.processIdentifier, 0) === 0); step++) delay(0.1)
  if (old.some(app => $.kill(app.processIdentifier, 0) === 0)) throw new Error("the old copy of the app does not close")
}
JS

rm -rf "$installed"
mv "$next" "$installed"
open "$installed"
echo "installed $installed"
