# t3/horion-32-full-check-green

- 2026-12-10 | health check | medium | tours | v4-c-1 was red: in Wednesday's day view the task chip "Take vitamins" (18:15) lies on the middle of Flat cleaning, so the hover landed on the chip; the app was right (the top block wins) | yes: the tour hovers the free lower part
- 2026-12-10 | health check | medium | tours | tab was red ("Tab 4 lands on a field"): Tab now visits every row of the panel (All day, Repeat, menus), the tour still expected a text field on each stop | yes: the tour follows PanelTabOrder's stops and checks that each text stop has the keyboard
- 2026-12-10 | missed by check | medium | tours | Both tours were red since 6 Dec: the full check only ran when an agent chose to run it, and it stopped at the first red tour, so later tours were never seen | yes: full-check.yml runs it on push to main and each night; verify.sh runs every tour and lists all red ones
- 2026-12-10 | health check | medium | tours | Three lists of tours disagreed; all-day-drag and meeting-alerts ran in no check | yes: one list, Tour.all; verify.sh runs `--walkthrough --list`
- 2026-12-10 | health check | low | tours | The v4-c-1 check said only "hovered" when it failed, not what it got | yes: the message names the reply, past and hover it saw
- 2026-12-10 | health check | medium | tours | The recorded e2e run lost the whole typed title once ("title typed into the draft ()"), then passed twice: it typed before the title field had the keyboard | yes: Driver.focusTitle() waits for the field; e2e uses it, 5 copies of the same wait loop are gone
- 2026-12-10 | review | medium | tours | The rewritten tab tour checked only that some text field had the keyboard, so a Tab that kept the title focused would pass | yes: a text stop needs a field, any other stop none, and date, start and end must have the keyboard in turn
- 2026-12-10 | review | medium | verify | A "known red" mark would hide a new failure in the same tour | yes: removed; no tour needed it
- 2026-12-10 | review | medium | CI | full-check.yml stopped a running check when a newer push came, so a commit on main could stay unchecked | yes: cancel-in-progress false
- 2026-12-10 | review | low | CI | full-check.yml kept no logs when the job hit its time limit | yes: failure() || cancelled(), as in ci.yml
- 2026-12-10 | review | low | verify | A hung tour stopped all later tours; tours read the loop's input | yes: each tour stops after 5 minutes, input from /dev/null
- 2026-12-10 | review | low | verify | The "at least 20 tours" line was a magic number | yes: removed; an empty list or a failed --list still fails
- 2026-12-10 | review | low | app | `Horion --list` without --walkthrough opened the real app | yes: --list alone prints the tours
- 2026-12-10 | review | low | tours | repeat: "nobody told" passed as 0 == 0 when the store was not the demo store | yes: the tour needs the demo store
- 2026-12-10 | review | low | tours | repeat-rules selects Long run itself when the grid click misses; clock-change checks the week number in the model, not the drawn row | no: copied review tours; the checks that follow still need the right event and week
- 2026-12-10 | review | low | app | AppModel.math is settable from any file, only for the clock-change tour | no: one line; a setter function is not smaller
- 2026-12-10 | health check | low | tours | The v4-e-email tour first put its email reminder into the shared demo Google data; a newer test that adds the same reminder then saw two and failed on CI | yes: the tour adds the reminder to its own demo server; the demo data stays as on main
- 2026-12-10 | health check | medium | performance | The speed check is red: week navigation p95 17.7 to 20.7 ms, budget 16.7 ms. Main of 6 Dec (d1afeab) gives 17.7 to 19.9 ms on this Mac at the same time, so it is not from this branch; this Mac had a load average of 3 to 4 from other agents | no: budget not changed; its own ticket HORION-64
