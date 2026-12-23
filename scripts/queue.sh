# The line on this Mac: builds, test runs and ui-check wait for each other. Every heavy script sources
# this file and calls
#   queue_wait "$@"
# before it does any work. When the line is free the script runs at once. Otherwise it prints one line and waits.
# A Mac with less than 24 GB of memory has one line for everything. A larger one has three, plus one for the jobs that
# need the screen (`queue_lines`). Two jobs in the same worktree always run one after the other.
#
# How: /usr/bin/lockf runs the script again while it holds one lock file that all worktrees share (in the main
# checkout's .git). The lock is freed when the script ends, also when it crashes or is killed.
# A script that already holds the lock (HORION_QUEUE_HELD is set) and calls another one does not wait for itself.
# A script that holds the lock and exits with 75 gives its turn back: it starts again from the top, at the end of the line.
# The job that holds the line writes its name and start time next to the lock (<lock>.holder), so that a
# waiting script can say for whom it waits. A job is stopped after 30 minutes (HORION_QUEUE_MINUTES), with all the
# processes it started, and exits with 124: a hung test does not block every worktree.

# Xcode when it is installed, else the Command Line Tools (enough to build, test and package).
if [ -z "${DEVELOPER_DIR:-}" ]; then
  DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
  [ -d "$DEVELOPER_DIR" ] || DEVELOPER_DIR="$(xcode-select -p)"
  export DEVELOPER_DIR
fi

# The lines this script may take. The screen has its own: only one job at a time shows Horion or presses real keys.
queue_lines() {   # <folder of the lock files> <arguments of the script>
  local base="$1/horion-queue"; shift
  if [ "$(sysctl -n hw.memsize)" -lt 24000000000 ]; then echo "$base.lock"; return; fi
  case "$(basename "$0") $*" in
    ui-check.sh*) echo "$base-screen.lock" ;;
    app.sh*--snapshot*|app.sh*--perf*) echo "$base-1.lock $base-2.lock $base-3.lock" ;;
    app.sh*) echo "$base-screen.lock" ;;
    *) echo "$base-1.lock $base-2.lock $base-3.lock" ;;
  esac
}

queue_wait() {
  [ -n "${HORION_QUEUE_HELD:-}" ] && return 0
  [ -x /usr/bin/lockf ] || return 0   # no lockf (not macOS): no line
  local self dir lines lock rc said=""
  dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"   # scripts/, also when the caller has already cd'd
  self="$dir/$(basename "$0")"
  # One job at a time in this worktree: jobs share its build folder, build/Horion.app and artifacts/.
  if [ -z "${HORION_QUEUE_TREE:-}" ]; then
    rc=0; HORION_QUEUE_TREE=1 /usr/bin/lockf -k "$(git -C "$dir" rev-parse --absolute-git-dir)/horion-tree.lock" /bin/bash "$self" "$@" || rc=$?
    exit $rc
  fi
  lines="$(queue_lines "$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir)" "$@")"
  while :; do
    for lock in $lines; do
      rc=0
      HORION_QUEUE_HELD=1 /usr/bin/lockf -k -s -t 0 "$lock" /bin/bash -c '. "$0"; queue_run "$@"' "$dir/queue.sh" "$lock" "$self" "$@" || rc=$?
      [ $rc -eq 75 ] || [ $rc -eq 76 ] || exit $rc   # 75: another job holds this line. 76: ours gave its turn back.
    done
    if [ -z "$said" ]; then said=1; echo "waiting in the line for: $(queue_holders $lines)$(basename "$0") starts when a line is free." >&2; fi
    sleep $((rc == 76 ? 5 : 1))
  done
}

# Runs one command that shows Horion, from a job of another line: only while no ui-check runs. Where one line is for
# everything this job holds it already.
queue_screen() {
  local lock
  if [ ! -x /usr/bin/lockf ] || [ "$(sysctl -n hw.memsize)" -lt 24000000000 ]; then "$@"; return; fi
  lock="$(git rev-parse --path-format=absolute --git-common-dir)/horion-queue-screen.lock"
  /usr/bin/lockf -k -s -t 0 "$lock" true || echo "waiting for the screen: $(queue_holders "$lock")" >&2
  /usr/bin/lockf -k "$lock" "$@"
}

# "build-app.sh in t3-1234, since 11:48 (3 min). " for each line that a running job holds.
queue_holders() {
  local lock pid start what
  for lock in "$@"; do
    { read -r pid; read -r start; read -r what; } 2>/dev/null < "${lock%.lock}.holder" || continue
    kill -0 "$pid" 2>/dev/null && printf '%s, since %s (%d min). ' "$what" "$(date -r "$start" +%H:%M)" $((($(date +%s) - start) / 60))
  done
}

# Runs inside lockf, so only one at a time: writes the holder file, then runs the script with the time limit.
# The file is not emptied at the end: a waiting script checks that its pid still runs.
queue_run() {
  local lock="$1" self="$2"; shift 2
  local holder="${lock%.lock}.holder" limit=$(( ${HORION_QUEUE_MINUTES:-30} * 60 )) start job dog rc=0
  start=$(date +%s)
  printf '%s\n%s\n%s\n' "$$" "$start" "$(basename "$self")${*:+ $*} in $(basename "$(dirname "$(dirname "$self")")")" \
    > "$holder" 2>/dev/null || true
  /bin/bash "$self" "$@" <&0 & job=$!
  # The watchdog: after the limit, stop the job and every process it started (a hung swift test has children).
  ( trap 'kill "$s" 2>/dev/null; exit 0' TERM
    sleep "$limit" & s=$!; wait "$s"
    echo "time limit: $(basename "$self") ran $((limit / 60)) minutes and is stopped, so the line moves on" >&2
    queue_kill_tree "$job" ) & dog=$!
  trap 'queue_kill_tree "$job"' TERM INT HUP   # this runner killed: the job must not run on outside the line
  wait "$job" || rc=$?
  # Past the limit the watchdog is still stopping the job: let it finish (its KILL step comes after 5 seconds).
  if [ $(( $(date +%s) - start )) -ge "$limit" ]; then rc=124; else kill "$dog" 2>/dev/null; fi
  wait "$dog" 2>/dev/null || true
  [ $rc -eq 75 ] && rc=76   # "back to the line", told apart from lockf's own 75 for a busy line
  return $rc
}

# Stops a process and all its descendants: TERM first, KILL after 5 seconds for any that are left.
# The tree is frozen (STOP) and listed again until the list stays the same: a stopped process cannot start a new one, so a
# test run that starts while the list is made is on it too.
# Every process that was stopped gets the signals, also one whose parent ended while the list was made.
queue_kill_tree() {
  local pids="" last list _
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    last="$list"
    list="$(queue_tree "$1" | sort -n)"
    kill -STOP $list 2>/dev/null
    pids="$(printf '%s\n' $pids $list | sort -nu)"
    [ "$list" = "$last" ] && break
  done
  kill -TERM $pids 2>/dev/null
  kill -CONT $pids 2>/dev/null
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    kill -0 $pids 2>/dev/null || return 0   # true while any one of them is alive
    sleep 0.5
  done
  kill -KILL $pids 2>/dev/null
  return 0
}
queue_tree() { local c; for c in $(pgrep -P "$1"); do queue_tree "$c"; done; echo "$1"; }
