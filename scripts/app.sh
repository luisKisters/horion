#!/bin/bash
# Starts the built app (build/Horion.app) with the given flags, in the line of scripts/queue.sh.
# Use this instead of starting build/Horion.app/... by hand: a Horion outside the line runs at the same time as
# builds, and ui-check has to wait for it.
#
# Usage: scripts/app.sh [--build | --build-debug] <Horion flags>
#   scripts/app.sh --snapshot v4-week --out artifacts/tmp/week.png    an off-screen picture (builds what changed first)
#   scripts/app.sh --perf                               the speed check
#   scripts/app.sh --demo                               the app on demo data; the line waits until it quits
#   scripts/app.sh --real                               the app on your own accounts and settings. Only when Luis asks for it.
# Without one of these it starts nothing: a wrong flag would open the real calendars.
# The app is stopped after 15 minutes, so that a forgotten app does not block the line.
set -euo pipefail
case " $* " in
  *" --demo "*|*" --fixture "*|*" --onboarding "*|*" --snapshot "*|*" --perf "*|*" --real "*) ;;
  *) sed -n '2,/^set /p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 2 ;;
esac
. "$(dirname "$0")/queue.sh"; queue_wait "$@"   # one job at a time on this Mac
cd "$(dirname "$0")/.."
case "${1:-}" in
  --build) shift; scripts/build-app.sh 2>&1 | tail -2 ;;
  --build-debug) shift; scripts/build-app.sh --debug 2>&1 | tail -2 ;;
esac
# Pictures and the speed check are in HorionHarness, not in the app. It is built here, and built again after a change.
# The speed check needs a release build; that has its own folder, because it is compiled with other flags than the app's.
case " $* " in
  *" --snapshot "*) FLAGS=(--product HorionHarness) ;;
  *" --perf "*) FLAGS=(-c release --product HorionHarness -Xswiftc -enable-testing --scratch-path .build/perf) ;;
  *) FLAGS=() ;;
esac
if [ ${#FLAGS[@]} -gt 0 ]; then
  mkdir -p artifacts/tmp
  swift build "${FLAGS[@]}" > artifacts/tmp/harness-build.log 2>&1 || { grep -E "error:" artifacts/tmp/harness-build.log | sort -u | head -20 || true; echo "the harness build failed (full log: artifacts/tmp/harness-build.log)"; exit 1; }
  BIN="$(swift build "${FLAGS[@]}" --show-bin-path)/HorionHarness"
else
  # Through `open`, so that macOS sees Horion as its own app. Started directly it counts as a part of the terminal, and
  # macOS hides its menu bar item, also later for the installed Horion, when the terminal is off in System Settings, Menu Bar.
  APP="$PWD/build/Horion.app"
  [ -d "$APP" ] || { echo "$APP not found: run scripts/app.sh --build ..."; exit 1; }
  mkdir -p artifacts/tmp; LOG="$PWD/artifacts/tmp/app.log"; : > "$LOG"
  # `open` ends at the time limit or on ⌃C, Horion does not: stop it, and wait until it is gone. Then show what it printed.
  HORION="^$(printf %s "$APP/Contents/MacOS/Horion" | sed 's/[][\.*^$+?(){}|]/\\&/g')( |\$)"
  trap 'while pkill -f "$HORION"; do sleep 0.2; done; cat "$LOG"' EXIT
  perl -e 'alarm shift; exec @ARGV' 900 open -n -W --stdout "$LOG" --stderr "$LOG" "$APP" --args "$@"
  exit
fi
[ -x "$BIN" ] || { echo "$BIN not found: run scripts/app.sh --build ..."; exit 1; }
# A new process, not `exec`: the speed check counts from the start of its process, and this one is as old as the build above.
perl -e 'alarm shift; exec @ARGV' 900 "$BIN" "$@"
