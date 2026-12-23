#!/bin/bash
# Builds Horion and installs it to /Applications, replacing and restarting the running instance.
#   scripts/install.sh        the current checkout (including uncommitted changes)
#   scripts/install.sh main   the latest origin/main, built in a temporary worktree after scripts/verify.sh --fast passes
# The Google client ID comes from the environment or .env (see build-app.sh).
# It waits in the line (scripts/queue.sh) and quits only /Applications/Horion.app, never a Horion of another worktree.
set -euo pipefail
. "$(dirname "$0")/queue.sh"; queue_wait "$@"   # one job at a time on this Mac
cd "$(dirname "$0")/.."
REPO="$PWD"
APP=/Applications/Horion.app

case "${1:-}" in
  "") SRC="$REPO"; echo "Building the current checkout ($(git rev-parse --abbrev-ref HEAD) @ $(git rev-parse --short HEAD))" ;;
  main)
    git fetch -q origin main
    SRC="$(mktemp -d)/horion-main"
    git worktree add -q --detach "$SRC" origin/main
    trap 'git -C "$REPO" worktree remove --force "$SRC"' EXIT
    echo "Building origin/main @ $(git rev-parse --short origin/main)"
    "$SRC/scripts/verify.sh" --fast ;;
  *) echo "usage: scripts/install.sh [main]"; exit 1 ;;
esac

# build before quitting, so a failed build leaves the running app alone
"$SRC/scripts/build-app.sh"

# quit the installed Horion only, politely. A Horion in a worktree has the same bundle id, so match the path.
osascript -l JavaScript -e "ObjC.import('AppKit'); ObjC.unwrap(\$.NSRunningApplication.runningApplicationsWithBundleIdentifier('com.luiskisters.horion'))
  .forEach(a => { if (ObjC.unwrap(a.bundleURL.path) === '$APP') a.terminate })" >/dev/null || true
RUNNING="^$APP/Contents/MacOS/Horion( |\$)"
# never kill it: a quit dialog about unsent guest edits may be open, and those edits exist only in memory
for _ in $(seq 240); do pgrep -f "$RUNNING" >/dev/null || break; sleep 0.25; done
if pgrep -f "$RUNNING" >/dev/null; then
  echo "Horion did not quit within 60 s (answer its quit dialog, or quit it yourself). Nothing was installed." >&2
  exit 1
fi

if [ -d "$APP" ]; then trash "$APP"; fi
cp -R "$SRC/build/Horion.app" "$APP"
open -n "$APP"   # -n: a Horion of a worktree with the same bundle id must not take its place
echo "Installed and started $APP"
