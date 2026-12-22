#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
output="${1:?use: tools/make-icon.sh <file.icns>}"
[ -f logo.png ] || { echo "logo.png is missing" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/AppIcon.iconset"

cat > "$work/icon.js" <<'JS'
const logo = sips.images[0]
const size = 512, margin = size * 0.1, side = size - 2 * margin
const radius = side * 0.225, right = margin + side, inset = margin + side * 0.12
const canvas = new Canvas(size, size)
canvas.fillStyle = "#ffffff"
canvas.beginPath()
canvas.moveTo(margin + radius, margin)
canvas.arcTo(right, margin, right, right, radius)
canvas.arcTo(right, right, margin, right, radius)
canvas.arcTo(margin, right, margin, margin, radius)
canvas.arcTo(margin, margin, right, margin, radius)
canvas.closePath()
canvas.fill()
canvas.drawImage(logo, inset, inset, size - 2 * inset, size - 2 * inset)
new Output(canvas, sips.outputPath, "public.png").addToQueue()
JS

sips -j "$work/icon.js" logo.png --out "$work/icon.png" > /dev/null
[ -s "$work/icon.png" ] || { echo "sips made no icon" >&2; exit 1; }

for entry in 16:16x16 32:16x16@2x 32:32x32 64:32x32@2x 128:128x128 256:128x128@2x 256:256x256 512:256x256@2x 512:512x512; do
  pixels="${entry%%:*}"
  sips -z "$pixels" "$pixels" "$work/icon.png" --out "$work/AppIcon.iconset/icon_${entry#*:}.png" > /dev/null
done
iconutil -c icns "$work/AppIcon.iconset" -o "$output"
