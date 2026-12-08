#!/bin/bash
# Tests what the tours cannot reach, with real key presses and real clicks: the global shortcuts (the app, menu and
# Join keys), the real menu bar menu, and clicks on the menu bar item, a menu row and an event in the window.
# It starts the built app on demo data, presses keys and clicks through cua-driver, looks at the app's windows from
# outside the app, and quits it. Takes about a minute.
#
# The keys and clicks go to the real desktop: Horion's window and menu appear on this Mac's screen while it runs, and
# the mouse pointer moves (it is left on Horion's window at the end). A click is sent only to a point found in Horion's
# own accessibility elements, and only when Horion's window or menu is the front window there.
# It stops at the first failed check, so that no further key or click reaches another app.
# An installed Horion (/Applications) is quit first and started again at the end, because two Horions would both
# answer the same shortcut.
# Before it starts it waits: up to 10 minutes for a Horion started outside the line to quit; then in the line of
# scripts/queue.sh. If a Horion started while it waited in the line, it goes back to the end.
# Only agents use this Mac, so it does not wait for an idle keyboard. On a Mac that a person uses, set
# HORION_CUA_IDLE_MIN (for example 3): it then also waits until the keyboard and mouse have been idle that many
# minutes, because it moves the real cursor, and goes back to the end of the line if they were used while it waited.
# No screenshot is taken: a picture of the desktop shows whatever else is open.
#
# Usage: scripts/cua-check.sh [--skip-build]
# Exit: 0 all checks passed, 1 a check failed, 2 it could not run (build failed, another Horion did not quit),
#       3 cua-driver is not set up on this Mac (say so in the PR).
# Set up once per Mac: install cua-driver (https://cua.ai/docs/cua-driver/quickstart), then `cua-driver permissions grant`.
#
# To add a check: press keys with gkey (a system-wide shortcut) or tkey (a key for Horion only), or click a point
# that ax_find returns, then call expect.
set -uo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.local/bin:$PATH"

command -v cua-driver >/dev/null || { echo "cua-driver is not installed on this Mac"; exit 3; }
[ "$(cua-driver permissions status 2>/dev/null | grep -c '✅ on')" -ge 2 ] \
  || { echo "cua-driver lacks Accessibility or Screen Recording: run cua-driver permissions grant"; exit 3; }
if ! cua-driver status >/dev/null 2>&1; then
  (cua-driver serve >/dev/null 2>&1 &)
  for _ in $(seq 20); do cua-driver status >/dev/null 2>&1 && break; sleep 0.5; done
  cua-driver status >/dev/null 2>&1 || { echo "the cua-driver daemon does not start"; exit 3; }
fi

IDLE=$(( ${HORION_CUA_IDLE_MIN:-0} * 60 ))   # 0: no idle wait (only agents use this Mac)
# Seconds since the last key press or mouse move. No reading counts as idle, so the wait cannot hang.
idle() { ioreg -c IOHIDSystem | awk -v d=999999 '/HIDIdleTime/ { d = int($NF / 1000000000); exit } END { print d }'; }
# Horions other than the installed one (that one is quit below and started again at the end).
others() { pgrep -fl 'Horion.app/Contents/MacOS/Horion' | grep -v ' /Applications/Horion.app/'; }
if [ -z "${HORION_QUEUE_HELD:-}" ]; then
  until [ "$(idle)" -ge $IDLE ]; do   # with 0 this is true at once
    [ -n "${said:-}" ] || { echo "waiting until the keyboard and mouse have been idle for $((IDLE / 60)) minutes: cua-check moves the real cursor"; said=1; }
    sleep 15
  done
  for waited in $(seq 0 5 600); do   # a Horion started outside the line would answer the same shortcuts
    others >/dev/null || break
    [ "$waited" -eq 0 ] && { others; echo "another Horion runs (above), started outside the line: waiting up to 10 minutes for it to quit"; }
    [ "$waited" -eq 600 ] && { echo "it still runs: quit it, or run this later"; exit 2; }
    sleep 5
  done
fi
. scripts/queue.sh; queue_wait "$@"   # one job at a time on this Mac
# Our turn. If a Horion started (or, with HORION_CUA_IDLE_MIN, someone used the Mac) while we waited in the line,
# give the turn back (75).
if others >/dev/null; then echo "a Horion started outside the line while cua-check waited: back to the end of the line"; exit 75; fi
if [ "$(idle)" -lt $IDLE ]; then echo "the Mac was used while cua-check waited in the line: back to the end of the line"; exit 75; fi

STATE=artifacts/tmp/app-state
PID=""; REOPEN=0
cleanup() {
  if [ -n "$PID" ]; then
    kill "$PID" 2>/dev/null
    for _ in $(seq 20); do kill -0 "$PID" 2>/dev/null || break; sleep 0.25; done   # gone before the installed one takes the keys
  fi
  [ $REOPEN -eq 1 ] && open -g /Applications/Horion.app
}
trap cleanup EXIT
trap 'exit 2' INT TERM

mkdir -p artifacts/tmp
if [ "${1:-}" != "--skip-build" ]; then
  scripts/build-app.sh > artifacts/tmp/cua-build.log 2>&1 || { tail -20 artifacts/tmp/cua-build.log; echo "the build failed"; exit 2; }
fi
[ -d build/Horion.app ] || { echo "build/Horion.app not found: run without --skip-build"; exit 2; }
BIN="$(cd build/Horion.app && pwd -P)/Contents/MacOS/Horion"
swiftc -O scripts/app-state.swift -o "$STATE" || { echo "scripts/app-state.swift does not compile"; exit 2; }

for other in $(pgrep -f 'Horion.app/Contents/MacOS/Horion'); do
  if ps -o command= -p "$other" | grep -q '^/Applications/Horion.app/'; then
    echo "quitting the installed Horion for the test, it starts again at the end"
    REOPEN=1; "$STATE" quit "$other"
    for _ in $(seq 20); do kill -0 "$other" 2>/dev/null || break; sleep 0.25; done
  fi
done
if pgrep -fl 'Horion.app/Contents/MacOS/Horion'; then
  echo "another Horion is still running (above). It would answer the same shortcuts: quit it, or run this later."
  exit 2
fi

cua() { perl -e 'alarm shift; exec @ARGV' 40 cua-driver call "$@"; }
# A recording cua-driver would save pictures of the desktop with every key press.
cua get_recording_state '{}' | grep -q '"enabled": *false' || { echo "cua-driver is recording: run cua-driver recording stop first"; exit 2; }
windows_json() { cua list_windows "{\"pid\":$PID}"; }
# How many normal windows Horion has, on screen or not. More than one is the "second window" bug.
windows() { windows_json | python3 -c "import sys,json; print(sum(1 for w in json.load(sys.stdin)['windows'] if w['layer']==0))"; }
window_id() { windows_json | python3 -c "import sys,json; print(next(w['window_id'] for w in json.load(sys.stdin)['windows'] if w['layer']==0))"; }
# gkey: a system-wide key press, as from the keyboard. tkey: a key press sent to Horion only, never to another app.
gkey() { cua hotkey "{\"keys\":[$1],\"scope\":\"desktop\"}" >/dev/null || { echo "FAIL  cua could not press $1"; exit 1; }; sleep 1.5; }
tkey() { cua hotkey "{\"keys\":[$1],\"pid\":$PID,\"window_id\":$(window_id)}" >/dev/null || { echo "FAIL  cua could not press $1"; exit 1; }; sleep 1.5; }
APP_KEY='"ctrl","cmd","r"'; MENU_KEY='"ctrl","cmd","e"'; JOIN_KEY='"ctrl","cmd","j"'   # the defaults in GlobalShortcut.swift
# expect "<what>" "<part of the state line>"...: passes when every part is in the state line. The first failure ends the run.
expect() {
  local what="$1" s; shift
  s="$("$STATE" state "$PID") windows=$(windows)"
  for want in "$@"; do
    case " $s " in *" $want "*) ;; *) echo "FAIL  $what   (wanted $want, got: $s)"; exit 1 ;; esac
  done
  echo "ok    $what"
}

"$BIN" --demo >/dev/null 2>&1 &
PID=$!
for _ in $(seq 40); do "$STATE" state "$PID" 2>/dev/null | grep -q "window=1" && break; sleep 0.5; done
sleep 1
# The demo app asks to come to the front, but macOS refuses that when the app in front (for example the agent's
# terminal behind another window) does not hand over. cua makes it the front app, as a click on it would.
"$STATE" state "$PID" | grep -q "active=1" || cua bring_to_front "{\"pid\":$PID,\"window_id\":$(window_id)}" >/dev/null; sleep 1

echo "== the app key: $APP_KEY"
expect "starts in front with one window" hidden=0 active=1 window=1 windows=1
gkey "$APP_KEY";  expect "in front: the key hides it" hidden=1 window=0 windows=1
gkey "$APP_KEY";  expect "hidden: the key shows it" hidden=0 active=1 window=1 windows=1
tkey '"cmd","m"'; expect "⌘M minimises it" window=0
gkey "$APP_KEY";  expect "minimised: the key brings the window back, still one" hidden=0 window=1 windows=1
tkey '"cmd","w"'; expect "⌘W closes it" window=0
gkey "$APP_KEY";  expect "closed: the key opens one window again" hidden=0 window=1 windows=1
"$STATE" hide "$PID"; sleep 1.5; expect "hidden with ⌘H" hidden=1 window=0
gkey "$APP_KEY";  expect "hidden with ⌘H: the key shows it, still one window" hidden=0 window=1 windows=1
PRESS="{\"tool\":\"hotkey\",\"args\":{\"keys\":[$APP_KEY],\"scope\":\"desktop\",\"post_action_wait\":\"none\"}}"
burst() { cua run_steps "{\"steps\":[$1]}" | grep -q '"ok": *true' || { echo "FAIL  cua could not send quick presses"; exit 1; }; sleep 1.5; }
burst "$PRESS,$PRESS";        expect "two quick presses: it is in front again" hidden=0 window=1 windows=1
burst "$PRESS,$PRESS,$PRESS"; expect "three quick presses: it ends hidden, so each press counts" hidden=1 window=0 windows=1

echo "== the menu key: $MENU_KEY"
gkey "$MENU_KEY"; expect "Horion hidden: the key opens the menu bar menu" menu=1
gkey "$MENU_KEY"; expect "the key closes the open menu" menu=0
sleep 2;          expect "and it stays closed" menu=0
gkey "$APP_KEY";  expect "the app key shows the window again" hidden=0 window=1 windows=1
gkey "$MENU_KEY"; expect "Horion in front: the key opens the menu" menu=1
cua press_key '{"key":"escape","scope":"desktop"}' >/dev/null; sleep 1.5   # the menu is open (checked above), so Escape goes to it
expect "Escape closes it" menu=0
sleep 2;          expect "and it stays closed" menu=0

echo "== the real mouse"
# Clicks move the real pointer and go through the system like a hand on the mouse (cua's desktop click, route
# global_input). Every point comes from Horion's own accessibility elements, read just before. Horion's window must
# be on screen for that: hidden or minimised, its menu bar item is not in the tree.
SCALE=$(cua get_screen_size '{}' | python3 -c "import sys,json; print(json.load(sys.stdin)['scale_factor'])")
# ax_find '<python test on the element e, its frame f, its label l>': prints the centre of the first match in screen
# points, then its label. Static texts are in "observations".
ax_find() {
  cua get_window_state "{\"pid\":$PID,\"window_id\":$(window_id),\"include_screenshot\":false,\"tree_format\":\"elements\",\"max_elements\":2000,\"timeout_ms\":3000}" \
    | python3 -c "
import sys,json,os,re
d=json.load(sys.stdin)
for e in d.get('elements',[])+d.get('observations',[]):
  f=e.get('frame'); l=e.get('label') or ''
  if f and f['w']>0 and f['h']>0 and ($1): print(round(f['x']+f['w']/2), round(f['y']+f['h']/2), l); break"
}
# click <x> <y> [menubar]: a real left click at that screen point. Without "menubar" it refuses unless the front window
# there is Horion's (the menu bar belongs to the system, so the menu bar item is checked by its element instead).
click() {
  if [ "${3:-}" != menubar ]; then
    local at; at="$("$STATE" at "$PID" "$1" "$2")"
    [ "$at" = mine=1 ] || { echo "FAIL  ($1,$2) is not on a Horion window, not clicking ($at)"; exit 1; }
  fi
  cua click "{\"scope\":\"desktop\",\"x\":$(awk "BEGIN{print int($1*$SCALE)}"),\"y\":$(awk "BEGIN{print int($2*$SCALE)}")}" | grep -q '"route": *"global_input"' \
    || { echo "FAIL  cua could not click at ($1,$2)"; exit 1; }
  cua get_cursor_position '{}' | python3 -c "import sys,json; p=json.load(sys.stdin); sys.exit(abs(p['x']-$1)>1 or abs(p['y']-$2)>1)" \
    || { echo "FAIL  the real pointer is not at ($1,$2) after the click"; exit 1; }
  sleep 1.5
}
need() { [ -n "$2" ] || { echo "FAIL  $1 is not in Horion's accessibility tree"; exit 1; }; }

expect "Horion in front, menu closed" hidden=0 window=1 menu=0
read -r IX IY _ <<< "$(ax_find "e.get('subrole')=='AXMenuExtra'")"; need "the menu bar item" "$IX"
click "$IX" "$IY" menubar; expect "a click on the menu bar item opens the menu" menu=1
click "$IX" "$IY" menubar; expect "a second click on it closes the menu" menu=0
click "$IX" "$IY" menubar; expect "a third click opens it again" menu=1
read -r OX OY _ <<< "$(ax_find "e['role']=='AXMenuItem' and l=='Open Horion'")"; need "the menu row Open Horion" "$OX"
read -r FX FY _ <<< "$("$STATE" frame "$PID")"; need "the window's frame" "$FX"   # the top strip of the window, wherever it is
read -r WX WY _ <<< "$(ax_find "e['role']=='AXStaticText' and l and $FX<=f['x']<$FX+1000 and $FY<=f['y']<$FY+80")"; need "the window's title text" "$WX"
click "$WX" "$WY";  expect "a click in Horion's window closes the menu" menu=0 hidden=0 window=1
# read again just before hiding: the countdown in the item changes its width every minute
read -r IX IY _ <<< "$(ax_find "e.get('subrole')=='AXMenuExtra'")"; need "the menu bar item" "$IX"
gkey "$APP_KEY";    expect "the app key hides Horion for the next check" hidden=1 window=0
click "$IX" "$IY" menubar; expect "Horion hidden: a click on the menu bar item opens the menu" menu=1
click "$OX" "$OY";  expect "a click on the row Open Horion shows Horion" hidden=0 window=1 windows=1 menu=0

# A real click on an event in the right column opens its panel: a text field holding the event's title appears.
read -r EX EY EL <<< "$(ax_find "e['role']=='AXButton' and re.match(r'\d\d:\d\d, ', l)")"; need "an event in the right column" "$EX"
export EL
title_field() { ax_find "e['role']=='AXTextField' and e.get('value') and e['value'] in os.environ['EL'].split(', ')"; }
[ -z "$(title_field)" ] || { echo "FAIL  a panel for \"$EL\" is open before the click"; exit 1; }
click "$EX" "$EY"
[ -n "$(title_field)" ] && echo "ok    a click on the event \"$EL\" opens its panel" \
  || { echo "FAIL  a click on the event \"$EL\" did not open its panel"; exit 1; }

echo "== the Join key: $JOIN_KEY"
# Again on the demo Thursday at 16:55: Office hours (17:00, Google Meet) shows its Join notification. The notification
# panel is Horion's window above layer 0 that is 496 wide (440 and its shadow room). --no-open-links: Join shows a
# toast instead of opening the browser.
notes() { windows_json | python3 -c "import sys,json; print(sum(1 for w in json.load(sys.stdin)['windows'] if w['layer']>0 and w.get('is_on_screen') and int(w['bounds']['width'])==496))"; }
expect_notes() {
  local n; n=$(notes)
  [ "$n" = "$1" ] && echo "ok    $2" || { echo "FAIL  $2   (wanted $1 notification panel, got $n)"; exit 1; }
}
kill "$PID"; for _ in $(seq 20); do kill -0 "$PID" 2>/dev/null || break; sleep 0.25; done
"$BIN" --demo --no-open-links --now 2026-10-01T16:55 >/dev/null 2>&1 &
PID=$!
for _ in $(seq 40); do [ "$(notes 2>/dev/null)" = 1 ] && break; sleep 0.5; done
expect_notes 1 "16:55, five minutes before a Meet call: the Join notification shows"
gkey "$JOIN_KEY"; expect_notes 0 "the Join key joins the call from any app: the notification goes"

echo "cua-check: all checks passed"
