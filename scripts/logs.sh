#!/bin/bash
# Prints Horion's log lines (HORION-33) from the macOS unified log: every store write, sync round, sign-in and failure.
# The lines hold no event text (see Sources/Horion/Services/Log.swift). Reads only; it does not wait in the line.
#
# Usage: scripts/logs.sh [--last 1h] [--errors] [--all]
#   --last <time>  how far back (log show syntax: 30m, 2h, 1d); default 1h
#   --errors       only the failures
#   --all          also the lines of the test runs (process xctest), not only the app's
set -euo pipefail
LAST=1h; ERR=""; PROC=' AND process == "Horion"'
while [ $# -gt 0 ]; do
  case "$1" in
    --last) LAST="${2:?--last needs a time, for example 2h}"; shift 2 ;;
    --errors) ERR=' AND messageType == error'; shift ;;
    --all) PROC=""; shift ;;
    *) sed -n '5,8p' "$0"; exit 2 ;;
  esac
done
exec log show --last "$LAST" --style compact --predicate "subsystem == \"com.luiskisters.horion\"$PROC$ERR"
