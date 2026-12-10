# Findings: t3/horion-34-install-button

- 2026-12-10 | review | low | install | The JXA quit hid its own errors (`2>&1`), so a failed polite quit fell back to `pkill` without a message | fixed: yes
- 2026-12-10 | review | low | install | With only /Applications/Horion.app quit, `open` could bring a worktree's Horion (same bundle id) to the front instead of starting the new one | fixed: yes, `open -n`
- 2026-12-10 | review | low | install | The old script also quit an old `Calendr.app`; the new one does not | fixed: no, the ticket says quit only /Applications/Horion.app
- 2026-12-10 | review | low | install | `install.sh main` now runs `verify.sh --fast` on a cold worktree: a cold debug build, `swift test` two times, then a cold release build, so it holds the line for several minutes | fixed: no, Luis decided on the fast check before the copy
- 2026-12-10 | health check | low | scripts | `verify.sh` runs `swift test` two times (once for the output, once for the pass check), which doubles the test time | fixed: no, `verify.sh` belongs to HORION-30
- 2026-12-10 | missed by check | medium | install | The old pattern `Horion.app/Contents/MacOS/Horion` also matched a running tour (`build/Horion.app/...`, seen live on 10 Dec); no check covers scripts that quit or kill processes | fixed: yes
- 2026-12-10 | review (CodeRabbit) | high | install | After the polite quit the script sent `pkill` after 5 s, which could kill Horion while its "unsent changes" quit dialog was open and lose the guest edits; the old AppleScript quit waited for the reply | fixed: yes, waits up to 60 s and then stops without installing, never kills
- 2026-12-10 | missed by check | medium | install | The own review checked that the polite quit works, but not what happens while the app shows a quit dialog; no check runs the quit step of install.sh
