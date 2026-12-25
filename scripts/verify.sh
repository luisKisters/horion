#!/bin/bash
# Full verification: grep gates, build, tests, app bundle, perf, launch time, DMG.
# Must pass before any step is called done.  Usage: scripts/verify.sh [--fast]
#   --fast: grep gates, build and tests only (what CI runs on every pull request).
# Design screenshots are not part of verification: scripts/designr-screenshots.sh is for the designr skill only.
set -euo pipefail
. "$(dirname "$0")/queue.sh"; queue_wait "$@"   # one job at a time on this Mac
cd "$(dirname "$0")/.."
FAST=0; [ "${1:-}" = "--fast" ] && FAST=1
step() { printf '\n\033[1m== %s\033[0m\n' "$1"; }

step "grep gates (animations only through the Motion tokens, no third-party packages, colours, type and radii only through tokens)"
# v2 animates, but every curve comes from `Motion` (one curve, four durations, Reduce Motion aware): no raw .easeIn/.linear/.default literals.
if grep -rnE "\.animation\(\s*\.|withAnimation\(\s*\.|NSAnimationContext\.runAnimationGroup|\.transaction \{ *\$0\.animation = nil" Sources; then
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
# path:lines, one per line; none today. Lower a number when the file gets shorter. To raise one, give the reason in the PR.
LONG=""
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

step "swift build (app and tests in one go, so the tests below start at once)"
mkdir -p artifacts
ROOT="$(pwd -P)/"
# On an error: every error line with its file name. Warnings: each one in Sources/ once (only the files this build
# compiled again report theirs, so an incremental build shows fewer).
swift build --build-tests > artifacts/build.log 2>&1 || {
  grep -E "^(error:|[^[:space:]].*error:)" artifacts/build.log | sed "s|^$ROOT||" | awk '!seen[$0]++' | head -30 || true
  echo "build failed (full log: artifacts/build.log)"; exit 1
}
tail -1 artifacts/build.log
WARN="$(grep "^${ROOT}Sources/.*: warning:" artifacts/build.log | sed "s|^$ROOT||" | awk '!seen[$0]++' || true)"
if [ -n "$WARN" ]; then
  head -20 <<<"$WARN"; echo "warnings in Sources/: fix them (full log: artifacts/build.log)"; exit 1
fi
echo "no warnings in Sources/"

step "swift test"
scripts/test.sh --skip-build

if [ $FAST -eq 0 ]; then
  step "build app bundle"
  scripts/build-app.sh 2>&1 | tail -2
  BIN=build/Horion.app/Contents/MacOS/Horion
  codesign --verify --deep build/Horion.app
  echo "signature ok"

  step "performance (week and month navigation p50/p95 with animations off, week with animations on, cold launch)"
  if [ -n "${HORION_SPEED_NOT_JUDGED:-}" ]; then      # only full-check.yml sets it
    scripts/app.sh --perf | tee artifacts/perf.txt | tail -14
    SPEED="; SPEED NOT JUDGED: a shared GitHub machine is too uneven, the numbers above are for reading only. Our own Macs judge the speed."
    echo "${SPEED#; }"
  else
    ok=0
    for attempt in 1 2 3; do
      if HORION_PERF_STRICT=1 scripts/app.sh --perf | tee artifacts/perf.txt | tail -14 && [ "${PIPESTATUS[0]}" -eq 0 ]; then ok=1; break; fi
      echo "perf attempt $attempt over budget, retrying"
    done
    [ $ok -eq 1 ] || { echo "performance budget missed"; exit 1; }
  fi

  step "real app launch (demo mode)"
  queue_screen "$BIN" --demo --print-launch

  step "DMG: build, mount, check app + Applications link + codesign, launch from the volume, detach"
  scripts/make-dmg.sh 2>&1 | tail -8
  ls -l dist/Horion.dmg
fi

step "verify passed${SPEED:-}"
