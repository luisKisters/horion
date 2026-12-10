#!/bin/bash
# Full verification: grep gates, build, tests, app bundle, walkthrough (E2E + video), feature tours, perf, launch time, DMG.
# Must pass before any step is called done.  Usage: scripts/verify.sh [--fast]
#   --fast: grep gates, build and tests only (what CI runs on every pull request).
# Design screenshots are not part of verification: scripts/designr-screenshots.sh is for the designr skill only.
set -euo pipefail
. "$(dirname "$0")/queue.sh"; queue_wait "$@"   # one job at a time on this Mac
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
FAST=0; [ "${1:-}" = "--fast" ] && FAST=1
step() { printf '\n\033[1m== %s\033[0m\n' "$1"; }

step "grep gates (animations only through the Motion tokens, no third-party packages, colours, type and radii only through tokens)"
# v2 animates, but every curve comes from `Motion` (one curve, four durations, Reduce Motion aware): no raw .easeIn/.linear/.default literals.
if grep -rnE "\.animation\(\s*\.|withAnimation\(\s*\.|NSAnimationContext\.runAnimationGroup|\.transaction \{ *\$0\.animation = nil" Sources | grep -v "^Sources/Horion/Headless"; then
  echo "raw animation curve found in app sources (use Motion.fast/base/slow/sheet/spring)"; exit 1
fi
if grep -q "\.package(" Package.swift; then echo "Package.swift has dependencies"; exit 1; fi
# Design tokens (v5): colours only from Theme.swift (the menu bar art may keep its own), type only from Typeface.swift, radii only from Radius.
if grep -rnE '"#[0-9A-Fa-f]{3,8}"' Sources/Horion/Views | grep -v -e "^Sources/Horion/Views/Theme.swift" -e "^Sources/Horion/Views/MenuBarViews.swift"; then
  echo "hex colour literal in Views/ (add a token to Theme.swift)"; exit 1
fi
if grep -rnE "\.ui\([0-9]" Sources | grep -v "^Sources/Horion/Views/Typeface.swift"; then
  echo ".ui(<size>) outside Typeface.swift (use a type token: .title15, .text, .small, .event)"; exit 1
fi
if grep -rnE "cornerRadius: *[0-9]" Sources; then
  echo "cornerRadius with a number literal (use a Radius token)"; exit 1
fi
# Failure log (HORION-33): only through `Log` (Services/Log.swift), and a log call never holds user text: no interpolation,
# no field that can hold a title, a description, a place, a guest, an address, a calendar name, a URL or a token.
if grep -rnE "\bLogger\(|os_log\(|NSLog\(" Sources | grep -v "^Sources/Horion/Services/Log.swift"; then
  echo "log call outside Log.swift (use Log.notice / Log.error / Log.check)"; exit 1
fi
# whole files, so a call over several lines is checked too
bad="$(find Sources -name '*.swift' ! -path Sources/Horion/Services/Log.swift -exec perl -0777 -ne '
    while (/\bLog\.(?:notice|error|check)(\((?:[^()]++|(?1))*\))/g) {
      my ($c, $at) = ($1, $-[0]);
      printf "%s:%d: %s\n", $ARGV, 1 + (substr($_, 0, $at) =~ tr/\n//), $c
        if $c =~ /\\\(|\.(title|notes|location|name|email|summary|url|attendees|description|token|refreshToken)\b|"\s*\+/;
    }' {} +)"
if [ -n "$bad" ]; then
  echo "$bad"; echo "a log call interpolates or names a field that can hold user text (log ids with .id(), counts, flags, errors)"; exit 1
fi
# and Log.swift itself: a Value is made only in that file, and from text only by .id (hashed)
if [ "$(grep -c "init(" Sources/Horion/Services/Log.swift)" != 1 ] || ! grep -q "fileprivate init(_ s: String)" Sources/Horion/Services/Log.swift \
   || grep -nE "func [A-Za-z]+\([^)]*\bString\b[^)]*\) -> Value" Sources/Horion/Services/Log.swift | grep -v "func id("; then
  echo "Log.Value must keep its fileprivate init, and only .id may take a String"; exit 1
fi
echo ok

step "file length (500-line rule: the files over 500 lines today may not grow, no other file in Sources/ or scripts/ may pass 500)"
# path:lines on 10 Dec 2026. Lower a number when the file gets shorter. To raise one, give the reason in the PR.
LONG="Sources/Horion/Model/AppModel.swift:861
Sources/Horion/Store/GoogleStore.swift:649
Sources/Horion/Views/Theme.swift:621
Sources/Horion/Model/PanelV4State.swift:607
Sources/Horion/Views/MenuBarViews.swift:596
Sources/Horion/Views/MenuBarStatusItem.swift:537
Sources/Horion/Store/EventKitStore.swift:516"
# git grep -c '' prints path:lines for every text file (tracked or new, not ignored); -I skips the font.
over="$(git grep --untracked -I -c '' -- Sources scripts | awk -F: 'NR == FNR { max[$1] = $2; next }
  { m = ($1 in max) ? max[$1] : 500; if ($2 > m) print $1 ": " $2 " lines, limit " m }' <(echo "$LONG") -)"
if [ -n "$over" ]; then
  echo "$over"; echo "file too long: split it (or raise its number in scripts/verify.sh and give the reason in the PR)"; exit 1
fi
echo ok

step "script tests (ticket.py and findings-digest.py with a fake Plane, pr-check.py on a temp repo, no network)"
for t in ticket-tests pr-check-tests; do
  out="$(python3 scripts/$t.py 2>&1)" || { echo "$out" | tail -40; echo "script tests failed: scripts/$t.py"; exit 1; }
  echo "$t: $(grep -E "^Ran " <<<"$out")"
done

step "swift build"
mkdir -p artifacts
ROOT="$(pwd -P)/"
# On an error: every error line with its file name. Warnings: each one in Sources/ once (only the files this build
# compiled again report theirs, so an incremental build shows fewer).
swift build > artifacts/build.log 2>&1 || {
  grep -E "^(error:|[^[:space:]].*error:)" artifacts/build.log | sed "s|^$ROOT||" | awk '!seen[$0]++' | head -30 || true
  echo "build failed (full log: artifacts/build.log)"; exit 1
}
tail -1 artifacts/build.log
WARN="$(grep "^${ROOT}Sources/.*: warning:" artifacts/build.log | sed "s|^$ROOT||" | awk '!seen[$0]++' || true)"
echo "$(grep -c . <<<"$WARN" || true) warnings in Sources/ (full log: artifacts/build.log)"
[ -z "$WARN" ] || head -20 <<<"$WARN"

step "swift test"
scripts/test.sh

if [ $FAST -eq 0 ]; then
  step "build app bundle"
  scripts/build-app.sh 2>&1 | tail -2
  BIN=build/Horion.app/Contents/MacOS/Horion
  codesign --verify --deep build/Horion.app
  echo "signature ok"

  step "walkthrough: the end-to-end tour on the v4 demo week, E2E assertions + artifacts/walkthrough.mov (2x, real animations sampled in real time, cursor + captions next to it)"
  mkdir -p artifacts
  "$BIN" --walkthrough --record artifacts/walkthrough.mov | tail -4
  rm -f artifacts/walkthrough.mov.sb-*
  swift scripts/extract-frames.swift artifacts/walkthrough.mov artifacts/frames 2 20 40 55 2>&1 | grep -E "duration|frame at"
  swift scripts/video-info.swift artifacts/walkthrough.mov > artifacts/tmp-videoinfo.txt 2>&1 || true
  python3 - <<'PY'
import re, json
t = open("artifacts/tmp-videoinfo.txt").read()
print(t.strip().splitlines()[0])
d = float(re.search(r"dur ([0-9.]+)", t).group(1))
assert "codec avc1" in t and "playable true" in t and "fps 60.0" in t, "video must be playable H.264 (avc1) at 60 fps"
assert "2880.0" in t and "1800.0" in t, "frames must be 2880x1800 (2x)"
assert 50 <= d <= 90, f"video duration {d}s outside 50-90s"
cur = json.load(open("artifacts/walkthrough.mov.cursor.json"))
assert cur["version"] == 1 and cur["samples"] and cur["clicks"], "cursor telemetry missing"
caps = json.load(open("artifacts/walkthrough.mov.captions.json"))
assert len(caps) >= 30 and all(a["end"] <= b["start"] + 1e-6 for a, b in zip(caps, caps[1:])), "captions missing or overlapping"
print(f"video duration {d:.1f}s ok, avc1 60 fps 2880x1800, {len(cur['clicks'])} clicks, {len(caps)} captions")
PY
  rm -f artifacts/tmp-videoinfo.txt

  step "unrecorded runs: every tour in the app's one list (Horion --walkthrough --list), checks only"
  # A new tour goes into Tour.all (Sources/Horion/Headless/WalkthroughTours.swift) only. Every tour runs, also after a red one.
  # A tour that is marked known red there (a known app bug with its own ticket) still runs; red, it prints a loud line and does not fail.
  LIST="$("$BIN" --walkthrough --list)"
  [ "$(grep -c . <<<"$LIST")" -ge 20 ] || { echo "the tour list is short or empty:"; echo "$LIST"; exit 1; }
  red=(); known=()
  while IFS=$'\t' read -r tour note; do
    if out=$("$BIN" --walkthrough "$tour" 2>&1 | tail -12); then
      echo "$tour: $(grep '^walkthrough:' <<<"$out" | sed 's/^walkthrough: //')${note:+ ($note, but green now: remove the mark)}"
    elif [ -n "$note" ]; then
      known+=("$tour"); printf '\033[1;33mKNOWN RED: %s (%s), not fixed yet:\033[0m\n' "$tour" "${note#known red: }"; grep '^ - ' <<<"$out" || echo "$out"
    else
      red+=("$tour"); printf '\033[1;31m%s failed:\033[0m\n' "$tour"; echo "$out"
    fi
  done <<<"$LIST"
  [ ${#known[@]} -eq 0 ] || printf '\033[1;33mKNOWN RED TOURS (each has its ticket in Tour.all): %s\033[0m\n' "${known[*]}"
  [ ${#red[@]} -eq 0 ] || { printf '\033[1;31mred tours: %s\033[0m\n' "${red[*]}"; exit 1; }

  step "performance (week and month navigation p50/p95 with animations off, week with animations on, cold launch)"
  ok=0
  for attempt in 1 2 3; do
    if HORION_PERF_STRICT=1 "$BIN" --perf | tee artifacts/perf.txt | tail -9 && [ "${PIPESTATUS[0]}" -eq 0 ]; then ok=1; break; fi
    echo "perf attempt $attempt over budget, retrying"
  done
  [ $ok -eq 1 ] || { echo "performance budget missed"; exit 1; }

  step "real app launch (demo mode)"
  "$BIN" --demo --print-launch

  step "DMG: build, mount, check app + Applications link + codesign, launch from the volume, detach"
  scripts/make-dmg.sh 2>&1 | tail -8
  ls -l dist/Horion.dmg
fi

step "verify passed"
