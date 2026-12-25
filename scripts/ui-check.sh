#!/bin/bash
# Checks Horion as a person uses it: starts the built app on demo data and drives it with real clicks and keys through Cua.
# Every target is found by its accessibility name, never by a position. One line per check. A check stops at its first
# failure and leaves a picture of Horion's window and the names of everything in it.
#
# Usage: scripts/ui-check.sh [--skip-build] [name...]                 all checks, or only these
#        scripts/ui-check.sh [--skip-build] --video <name> <out.mp4>  one check, recorded (only Horion's window, waits cut out)
# Exit: 0 passed, 1 a check failed, 2 it could not run, 3 Cua is not set up on this Mac (say so in the PR),
#       4 someone uses the Mac, 5 every check was skipped: nothing was tested.
#
# It moves the real mouse and takes the keyboard for about 5 minutes, or seconds for one check. So it runs only when nobody touched the Mac for 5 minutes
# (HORION_UI_IDLE_MIN; 0 on the MacBook Air, where nobody sits), and it stops when somebody
# takes the mouse. An installed Horion is quit first and started again at the end: two Horions would answer the same shortcuts. Turn on Do Not Disturb: a banner over the window cannot be seen.
#
# HORION_UI_FRAME="0 100 1680 919 0 0 1680 1019 " starts Horion at another place (x y width height from the bottom left, then the screen).
# A new check is a file scripts/ui/checks/<name>.py: one line that says what it checks, and `def check(app)`. See horion.py.
set -uo pipefail
. "$(dirname "$0")/queue.sh"; queue_wait "$@"   # the screen has its own line
cd "$(dirname "$0")/.."
mkdir -p artifacts/tmp
if [ "${1:-}" = "--skip-build" ]; then shift; else
  scripts/build-app.sh --debug > artifacts/tmp/ui-build.log 2>&1 || { grep "error:" artifacts/tmp/ui-build.log | sort -u | head; echo "the build failed (artifacts/tmp/ui-build.log)"; exit 2; }
fi
[ -d build/Horion.app ] || { echo "build/Horion.app not found: run without --skip-build"; exit 2; }
MAC=artifacts/tmp/ui-mac
[ "$MAC" -nt scripts/ui/mac.swift ] || swiftc scripts/ui/mac.swift -o "$MAC" || { echo "scripts/ui/mac.swift does not compile"; exit 2; }

PYTHONDONTWRITEBYTECODE=1 exec python3 -u scripts/ui/run.py "$@"
