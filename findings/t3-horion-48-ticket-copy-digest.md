# t3/horion-48-ticket-copy-digest

- 2026-12-10 | review | high | scripts | Python byte code in `scripts/__pycache__` was committed (on main since eeae603), so each run of a script changed a tracked file | yes: untracked, and `__pycache__/` is in .gitignore
- 2026-12-10 | review | medium | findings digest | The week was picked by the finding's date, so a branch that merged days after its review never reached a digest | yes: the digest takes the lines that reached main in the last 7 days
- 2026-12-10 | review | medium | scripts | The copy before `ticket.py body` was plain text, which drops links, code and lists made in Plane's editor | yes: the raw HTML is saved too
- 2026-12-10 | review | low | scripts | A failed write to Plane stopped `body` before it printed where the copy was | yes: the path is printed before the write
- 2026-12-10 | review | low | scripts | A failed chmod on the token file said "No Plane token" | yes: the chmod comes after the read, so its own error shows
- 2026-12-10 | review | low | findings digest | `--install` did not make ~/Library/LaunchAgents when it is missing | yes
- 2026-12-10 | review | low | findings digest | Each weekly run leaves one temp folder with two scripts | no: macOS clears $TMPDIR, and the rules here forbid rm
- 2026-12-10 | review | low | findings digest | The job fetches main twice (for git archive, and in the script for a run by hand) | no: one extra fetch a week, keeps --dry-run correct by hand
- 2026-12-10 | review | low | findings digest | A second run on another day of the same week makes a second ticket that overlaps | no: the LaunchAgent runs once a week
- 2026-12-10 | review | low | scripts | The python tests in `scripts/ticket-tests.py` are not in `scripts/verify.sh` | no: open PRs change verify.sh now; add them in a follow-up
- 2026-12-10 | missed by check | low | scripts | `ticket.py body` could clear a ticket's plan with an empty file | why missed: no check runs the python scripts; verify.sh tests Swift only
