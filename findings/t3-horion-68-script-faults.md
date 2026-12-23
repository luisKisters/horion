# HORION-68: faults in the scripts

- 2026-12-23 | review | medium | scripts | a ui-check that was stopped from outside left the installed Horion closed: SIGTERM skips `finally` | fixed: yes, also when a second signal comes or the first comes while Horion quits
- 2026-12-23 | review | medium | event clipboard | the demo wrote to the real clipboard, so every run of the checks replaced what the person had copied | fixed: yes, the demo has its own, with a test
- 2026-12-23 | review | medium | scripts | a skipped check counted as passed: a run that tested nothing ended with 0 | fixed: yes, it ends with 5, and the last line counts
- 2026-12-23 | review | low | scripts | designr-screenshots.sh counted old pictures when design/states.json could not be read | fixed: yes
- 2026-12-23 | review | medium | scripts | verify.sh and make-dmg.sh started Horion while a ui-check used the screen | fixed: yes, they wait for the screen and say so
- 2026-12-23 | review | low | scripts | install.sh opens the installed Horion also while a ui-check runs on this Mac | fixed: no, `open` returns before Horion is up, so a lock around it would not help; it is started by hand only
