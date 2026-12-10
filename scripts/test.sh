#!/bin/bash
# Runs the unit tests (swift test) in the line of scripts/queue.sh. Use it to see one test fail without your fix.
# Usage: scripts/test.sh [--filter <name>]     every flag goes to swift test; without flags it runs all tests
# Prints the result lines and the failures. The full log is in artifacts/test.log.
set -euo pipefail
. "$(dirname "$0")/queue.sh"; queue_wait "$@"   # one job at a time on this Mac
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
mkdir -p artifacts
LOG=artifacts/test.log
rc=0; swift test "$@" > "$LOG" 2>&1 || rc=$?
grep -E "Test run |✘|^(error:|[^[:space:]].*error:)" "$LOG" | sed "s|^$(pwd -P)/||" | tail -20 || true
if [ $rc -ne 0 ] || ! grep -q "Test run with .* passed" "$LOG"; then echo "tests failed (full log: $LOG)"; exit 1; fi
if grep -q "Test run with 0 tests" "$LOG"; then echo "no test matches: $*"; exit 1; fi
