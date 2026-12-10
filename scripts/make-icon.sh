#!/bin/bash
# Regenerates design/icon/AppIcon.icns from icon.svg. (menubar.svg is the master of the menu bar glyph, which the app draws
# in code: MenuBarStatusItem.swift.) Skips when AppIcon.icns is newer than icon.svg, unless --force is given.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

OUT=design/icon/AppIcon.icns
if [ "${1:-}" != "--force" ] && [ -f "$OUT" ] && [ ! design/icon/icon.svg -nt "$OUT" ]; then
  echo "$OUT is up to date (use --force to regenerate)"; exit 0
fi

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
render() { # svg size out  (renderer emits a retina-scaled PNG, so normalise with sips)
  swift scripts/render-svg.swift "$1" "$TMP/raw.png" "$2"
  sips -z "$2" "$2" "$TMP/raw.png" --out "$3" >/dev/null
}

render design/icon/icon.svg 1024 "$TMP/master.png"
SET="$TMP/AppIcon.iconset"; mkdir "$SET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$TMP/master.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d "$TMP/master.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$OUT"
echo "Wrote $OUT"
