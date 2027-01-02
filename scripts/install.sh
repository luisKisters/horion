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
# what this script makes on the way; the signed build in it must not stay when the install fails
TMP="$(mktemp -d)"
trap 'if [ "$SRC" != "$REPO" ]; then git -C "$REPO" worktree remove --force "$SRC" || true; fi; rm -rf "$TMP"' EXIT
SRC="$REPO"

case "${1:-}" in
  "") SRC="$REPO"; echo "Building the current checkout ($(git rev-parse --abbrev-ref HEAD) @ $(git rev-parse --short HEAD))" ;;
  main)
    git fetch -q origin main
    SRC="$TMP/horion-main"
    git worktree add -q --detach "$SRC" origin/main
    echo "Building origin/main @ $(git rev-parse --short origin/main)"
    "$SRC/scripts/verify.sh" --fast ;;
  *) echo "usage: scripts/install.sh [main]"; exit 1 ;;
esac

# build and sign before quitting, so a failure leaves the running app alone
"$SRC/scripts/build-app.sh"

# The same signature for every install, so that macOS does not ask for the Keychain password again after each one. Only here:
# test builds get a new signature each time and must ask before they can read the Google sign-in. Without a Developer ID nothing changes.
# Signed outside the checkout, so that no build with this signature stays there, also when the install fails.
NEW="$TMP/Horion.app"; mv "$SRC/build/Horion.app" "$NEW"
ID="$(security find-identity -v -p codesigning | awk '/"Developer ID Application:/ { print $2; exit }')"
if [ -z "${SIGNING_IDENTITY:-}" ] && [ -n "$ID" ]; then
  codesign --force --sign "$ID" --options runtime --timestamp=none --entitlements "$SRC/scripts/Horion.entitlements" "$NEW"
elif [ -z "${SIGNING_IDENTITY:-}" ]; then
  echo "note: no valid Developer ID certificate on this Mac, so macOS will ask for the Keychain password again" >&2
fi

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
mv "$NEW" "$APP"
open -n "$APP"   # -n: a Horion of a worktree with the same bundle id must not take its place
echo "Installed and started $APP"
