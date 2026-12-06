#!/bin/bash
# Starts the built app (build/Horion.app) with the given flags, in the line of scripts/queue.sh.
# Use this instead of starting build/Horion.app/... by hand: a Horion outside the line runs at the same time as
# builds and tours, and cua-check has to wait for it.
#
# Usage: scripts/app.sh [--build] <Horion flags>
#   scripts/app.sh --build --walkthrough v4-d-3          build, then run one tour
#   scripts/app.sh --snapshot week --out artifacts/tmp/week.png
#   scripts/app.sh --demo                               the app on demo data; the line waits until you quit it
set -euo pipefail
. "$(dirname "$0")/queue.sh"; queue_wait "$@"   # one job at a time on this Mac
cd "$(dirname "$0")/.."
if [ "${1:-}" = "--build" ]; then shift; scripts/build-app.sh 2>&1 | tail -2; fi
BIN=build/Horion.app/Contents/MacOS/Horion
[ -x "$BIN" ] || { echo "$BIN not found: run scripts/app.sh --build ..."; exit 1; }
exec "$BIN" "$@"
