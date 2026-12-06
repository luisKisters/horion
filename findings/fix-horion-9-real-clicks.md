# fix/horion-9-real-clicks

- 2026-12-06 | missed by check | medium | tours | The tours clicked controls by calling the app code, so a control that ignores a real click still passed. Real clicks found 2 bugs: Esc does not close a right-column menu while a field is focused, and the header teammate chip ignores a real click | no: HORION-11; those two steps stay simulated and say so
- 2026-12-06 | missed by check | low | tours | Hard-coded click points had gone stale (week numbers switch, teammate chip) and the simulated click hid it; e2e silently set week numbers through the model | yes: named anchors, no silent fallback
- 2026-12-06 | health check | medium | tours | Synthetic clicks cannot reach SwiftUI content inside a scroll view (grid, right column, Settings) because the off-screen window is never truly key; AppKit drops them | no: by design; those clicks call the app code and each tour prints how many clicks were real
- 2026-12-06 | health check | medium | tours | Another thread's Horion (--demo) running at the same time made Return stop saving in the tours (e2e, all-day-drag) | no: HORION-10 (one queue for runs)
- 2026-12-06 | health check | medium | tours | v4-c-1 ("Flat cleaning: declined, past, hovered"), v4-d-4 ("Esc closes the menu") and tab ("Tab 4 lands on a field") already fail on main, so the full verify.sh fails | no: v4-d-4 is HORION-11; the other two need their own ticket
- 2026-12-06 | health check | low | tours | One e2e run of four lost the first typed letter ("offee with Mara"): typing can start before the field has the keyboard | no: rare, not from this change
- 2026-12-06 | review | low | PR video | The click ring stood still on held frames | yes: frames are drawn one by one while the ring fades
- 2026-12-06 | review | low | PR video | One caption chip could mix two keycap fonts | yes: one font per chip
- 2026-12-06 | review | low | PR video | pr-video.sh stopped without a message when the tour crashed or the app had no clicks line | yes
- 2026-12-06 | review | low | tours | A click into a scroll view still recorded a click before failing; a missing chip anchor had no check of its own; the real drag did not check for a scroll view | yes
- 2026-12-06 | review | low | PR video | The pointer used the 1x cursor bitmap | yes: 2x
- 2026-12-06 | review | low | tours | The "On brightens on hover" check in v4-a was removed | yes, on purpose: Settings now uses a switch, not the segmented control the check was written for
- 2026-12-06 | review | low | tours | Appearance clicks (Paper, Black) still use fixed points and call setDark themselves; they are inside the Settings scroll view, so they stay simulated | no: out of scope
- 2026-12-06 | review | low | tours | inScrollView uses AppKit hit-testing, which may call a SwiftUI overlay over a scroll view "inside" | no: the undo pill over the grid is counted real, as expected
- 2026-12-06 | review | low | tours | clickPoint is now a one-line alias of click(at:seconds:) | no: keeps 8 call sites unchanged
