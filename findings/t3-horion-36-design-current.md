# t3/horion-36-design-current

What reads `design/` and `artifacts/` (checked before the removal, 10 Dec 2026):
- Build: `scripts/build-app.sh` copies `design/icon/AppIcon.icns`; `scripts/make-icon.sh` reads `design/icon/icon.svg` (and wrote `MenuBarTemplate*.png`, which nothing read). `t3.json` reads `design/icon/icon.svg`. The app font is `Sources/Horion/Resources/Fonts/`.
- Tests: `FixtureV4Tests` read `design/mockup-v4/index.html` (now `design/current/index.html`). `AuditTests.statesJSON()` reads `design/states.json` (no caller). `PaletteV5Tests` reads no file: its tables were generated once by `scripts/v5-tokens.js` from `design/mockup-v11`.
- Scripts: `designr-screenshots.sh` and `render-mockup.swift` read `design/states.json`; `render-mockup.swift` renders `<mockupDir>/index.html` (now `design/current`). `v5-tokens.js` read `design/mockup-v11/readability.js`. `audit-evidence.py` wrote pictures into `artifacts/dmg-audit/`.
- `.github/`: the PR template named `design/LOCKED.md`; `pr-check.py` allowed pictures under `design/`. `Package.swift` reads nothing in `design/`.

- 2026-12-10 | review | medium | docs | `artifacts/dmg-audit/README.md` showed 12 pictures that this PR removes, and `audit-evidence.py` wrote new ones into the tracked folder | yes: the table names commit b6614cf for the pictures; the script writes to `artifacts/tmp/dmg-audit`
- 2026-12-10 | review | low | docs | AGENTS.md had two overlapping bullets; "after each round" could mean after each picker round | yes: one bullet, tied to the PR that builds the change
- 2026-12-10 | review | low | docs | `design/current/README.md` linked `design/RULES.md`, which is not on main yet (HORION-54 branch) | yes: the line is gone; the HORION-54 PR can add the link
- 2026-12-10 | review | low | docs | `DemoDataV4.swift` named mockup line numbers that no longer match | yes: removed
- 2026-12-10 | review | low | design system | `foundations.md` described sliders and Paper options of the removed v11 mockup | yes: removed, the values stay
- 2026-12-10 | review | low | scripts | `scripts/v5-tokens.js` and its 3 v11 files (1,424 lines) could not regenerate `PaletteV5Tests` any more: 10 values there are the later fitted states | yes: both removed; the comments say where the history is
- 2026-12-10 | review | low | scripts | the `design/icon/` exception in `pr-check.py` was dead: the icon is `.icns` and `.svg`, not a picture | yes: no picture may be added anywhere
- 2026-12-10 | review | low | tests | `AuditTests.statesJSON()` has no caller | no: not this ticket, it was dead on main too
- 2026-12-10 | health check | low | design | `design/states.json` had the keys `delete-recurring` and `edit-recurring` twice | yes: once each
- 2026-12-10 | health check | low | design | about 60 code comments name a function of a removed mockup HTML (for example `popHTML` in mockup-v4) | no: the round folders and their DECISIONS.md stay, and git history has the HTML; rewriting the comments is the audit's comment ticket
- 2026-12-10 | health check | low | design | the designr skill copy in `.agents/skills/designr/` names `LOCKED.md` (SKILL.md:22) and `design/mockup-v4/index.html` and `IMPLEMENTATION-PLAN.md` (examples/calendr/README.md:5-7) | no: the ticket says not to edit the skill
- 2026-12-10 | health check | low | design | open PR #35 (Nov 23) edits `design/design-system/README.md`, which this PR rewrites | no: it will conflict; that PR is stale
- 2026-12-10 | missed by check | low | design | `design/current/` did not exist, though AGENTS.md sent every visual change there | yes: no check reads AGENTS.md paths; a doc that names a missing folder passes every check
- 2026-12-10 | health check | medium | tours | full `verify.sh` stops at tour `v4-c-1` ("Flat cleaning: declined, past true, hovered"); the walkthrough, e2e, v4-a and v4-b passed before it | no: it fails on main too, its own ticket HORION-32
- 2026-12-10 | health check | medium | tests | CI `verify` crashed once in `PeopleTests.guestSuggestionsComeFromGoogleToo` (nil unwrap at line 46, "Flat dinner" not found); it passes on this Mac | no: this PR does not touch it; re-run on CI
