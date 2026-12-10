# t3/horion-58-plane-key-env

- 2026-12-10 | review | medium | ticket tool | The .env parser took `PLANE_TOKEN = x` with spaces, which build-app.sh cannot run as shell code | fixed: yes, only the shell form `PLANE_TOKEN=x` counts
- 2026-12-10 | review | medium | ticket tool | A .env with Windows line ends gave a key that ends in "\r"; Python then prints the key in its error | fixed: yes, the value is stripped, with a test
- 2026-12-10 | review | low | ticket tool | The tests took GIT_DIR and the global git config from the caller; from a git hook they could write into the real repo | fixed: yes, the tests remove the GIT_ variables and ignore the global config
- 2026-12-10 | review | low | ticket tool | The fallback to the working folder could read the .env of any repo when ticket.py runs from a copy | fixed: yes, no fallback; findings-digest.py tells ticket.py where the checkout is
- 2026-12-10 | review | low | findings digest | `--until` at 00:00:00 of today counts a merge at exactly midnight in two weeks | fixed: yes, `--until` is 23:59:59 of the last day
- 2026-12-10 | review | low | ticket tool | A copy of a picture-only text is saved as .html only, and `body` cannot restore .html | fixed: yes, the message says to restore it by hand
- 2026-12-10 | review | low | ticket tool | to_text(old) ran three times; a test checked that other .env keys stay out of the environment, which could never fail | fixed: yes, both removed
- 2026-12-10 | review | low | ticket tool | The tests do not delete their temp folders | no: the existing tests do not either, and the files are in the system temp folder
- 2026-12-10 | review | low | main checkout | The main checkout is on an old branch whose .gitignore does not list .env, and .env now holds the Plane key | no: this PR changes nothing in the main checkout; once it is back on main, .env is ignored
- 2026-12-10 | coderabbit (PR #79) | low | findings digest | The git query read the last 7x24 hours but the title named 7 days up to today | fixed: yes, both use the 7 whole days before today, with a test on a fake repo
- 2026-12-10 | coderabbit (PR #79) | low | findings digest | The log path was not XML-escaped in the LaunchAgent plist | fixed: yes, with a test
- 2026-12-10 | coderabbit (PR #79) | low | ticket tool | `body` saved no copy when the old text was only a picture | fixed: yes, the HTML copy is always saved, with a test
- 2026-12-10 | coderabbit (PR #79) | low | ticket tool | Two `body` runs in one second overwrote the first copy | fixed: yes, the second copy gets "-2", with a test
- 2026-12-10 | coderabbit (PR #79) | low | ticket tool | The copies were not closed before the PATCH, so a failed write did not stop it | fixed: yes, `with open`
- 2026-12-10 | missed by check | low | ticket tool | `ticket.py new --help` made a ticket named "--help" | missed because verify.sh did not run scripts/ticket-tests.py and no test tried --help; verify.sh --fast runs them now
