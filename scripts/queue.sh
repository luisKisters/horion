# The line on this Mac: builds, test runs, tours, videos and cua-check run one after the other, never at the same time
# (8 GB of memory, and cua-check needs the screen to itself). Every heavy script sources this file and calls
#   queue_wait "$@"
# before it does any work. When the line is free the script runs at once. Otherwise it prints one line and waits.
#
# How: /usr/bin/lockf runs the script again while it holds one lock file that all worktrees share (in the main
# checkout's .git). The lock is freed when the script ends, also when it crashes or is killed.
# A script that already holds the lock (HORION_QUEUE_HELD is set) and calls another one does not wait for itself.
# A script that holds the lock and exits with 75 gives its turn back: it starts again from the top, at the end of the line.
# The job that holds the line writes its name and start time next to the lock (horion-queue.holder), so that a
# waiting script can say for whom it waits. A job is stopped after 30 minutes (HORION_QUEUE_MINUTES), with all the
# processes it started, and exits with 124: a hung test does not block every worktree.
queue_wait() {
  [ -n "${HORION_QUEUE_HELD:-}" ] && return 0
  [ -x /usr/bin/lockf ] || return 0   # no lockf (not macOS): no line
  local self dir lock rc=0 pid start what
  dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"   # scripts/, also when the caller has already cd'd
  self="$dir/$(basename "$0")"
  lock="$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || echo /tmp)/horion-queue.lock"
  /usr/bin/lockf -k -s -t 0 "$lock" true || rc=$?
  if [ $rc -eq 75 ]; then   # EX_TEMPFAIL: another job holds it
    { read -r pid; read -r start; read -r what; } 2>/dev/null < "${lock%.lock}.holder" || pid=""
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      what="$what, since $(date -r "$start" +%H:%M) ($(( ($(date +%s) - start) / 60 )) min)"
    else
      what="another build, test run or tour (it does not say which)"   # a checkout with an older queue.sh
    fi
    echo "waiting in the line for: $what. $(basename "$0") starts when it ends." >&2
  elif [ $rc -ne 0 ]; then  # for example a sandbox that may not create the lock file
    echo "warning: cannot open $lock, $(basename "$0") runs without waiting in the line" >&2
    return 0
  fi
  rc=0
  HORION_QUEUE_HELD=1 /usr/bin/lockf -k "$lock" /bin/bash -c '. "$0"; queue_run "$@"' "$dir/queue.sh" "$lock" "$self" "$@" || rc=$?
  [ $rc -eq 75 ] && exec /bin/bash "$self" "$@"
  exit $rc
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
