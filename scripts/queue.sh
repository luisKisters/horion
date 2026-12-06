# The line on this Mac: builds, test runs, tours, videos and cua-check run one after the other, never at the same time
# (8 GB of memory, and cua-check needs the screen to itself). Every heavy script sources this file and calls
#   queue_wait "$@"
# before it does any work. When the line is free the script runs at once. Otherwise it prints one line and waits.
#
# How: /usr/bin/lockf runs the script again while it holds one lock file that all worktrees share (in the main
# checkout's .git). The lock is freed when the script ends, also when it crashes or is killed.
# A script that already holds the lock (HORION_QUEUE_HELD is set) and calls another one does not wait for itself.
queue_wait() {
  [ -n "${HORION_QUEUE_HELD:-}" ] && return 0
  [ -x /usr/bin/lockf ] || return 0   # no lockf (not macOS): no line
  local self dir lock rc=0
  dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"   # scripts/, also when the caller has already cd'd
  self="$dir/$(basename "$0")"
  lock="$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || echo /tmp)/horion-queue.lock"
  /usr/bin/lockf -k -s -t 0 "$lock" true || rc=$?
  if [ $rc -eq 75 ]; then   # EX_TEMPFAIL: someone else holds it
    echo "waiting in the line: another build, test run or tour runs on this Mac. $(basename "$0") starts when it ends." >&2
  fi
  export HORION_QUEUE_HELD=1
  exec /usr/bin/lockf -k "$lock" /bin/bash "$self" "$@"
}
