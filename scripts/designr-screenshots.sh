#!/bin/bash
# Design screenshots for the designr skill: renders every state in design/states.json offscreen into
# artifacts/screenshots/<name>.png, so a design round can look at the real app next to its mockup.
#
# This is NOT a test and verifies nothing. Do not run it to check a change: use scripts/verify.sh.
# It launches the app once per state (52 states, several minutes, heavy on the CPU), so it asks for
# --designr to make sure it only runs on purpose.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "${1:-}" != "--designr" ]; then
  echo "designr-screenshots.sh renders design screenshots for the designr skill. It is not a test." >&2
  echo "To verify a change, run scripts/verify.sh --fast. To render the screenshots anyway: $0 --designr" >&2
  exit 2
fi
. "$(dirname "$0")/queue.sh"; queue_wait "$@"   # one job at a time on this Mac
swift build --product HorionHarness >/dev/null
BIN="$(swift build --show-bin-path)/HorionHarness"
OUT=artifacts/screenshots
mkdir -p "$OUT"
# Read first: a list that cannot be read ends the script here.
LIST="$(python3 - <<'PY'
import json
d = json.load(open("design/states.json"))
for name, s in d["states"].items():
    print(f"{name}\t{s.get('state', name)}\t{s.get('size', d['size'])}")
PY
)"
fail=0 made=0
while IFS=$'\t' read -r name state size; do
  if "$BIN" --snapshot "$state" --out "$OUT/$name.png" --size "$size" >/dev/null; then made=$((made + 1)); else echo "FAILED: $name"; fail=1; fi
done <<< "$LIST"
echo "rendered $made screenshots into $OUT"
exit $fail
