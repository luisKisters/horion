# t3/horion-41-clock-change

- 2026-12-10 | missed by check | low | time grid | T1 drag one hour off on 25 Oct and T5 all-day lane on the 25-hour day | yes: no test drove the drag or the layout on a clock-change day; the date math tests stopped at `CalendarMath`, now `ClockChangeTests` and `ClockChangeDragTests` cover them
- 2026-12-10 | missed by check | low | go to date | T3 "w10" on 1 to 3 January opened the year before | yes: the week tests only ran on 29 Sep, never at the turn of the year
- 2026-12-10 | missed by check | low | sidebar | T4 week numbers one too low with a Sunday start | yes: all tests use a Monday start
- 2026-12-10 | review | low | time grid | A moved event keeps its real length (as Apple Calendar does), but the drag ghost draws that length on the wall clock: an event that covers 02:00 to 03:00 on 25 Oct ends one hour earlier on screen than the ghost showed | no: the start now lands where dropped (the ticket); the ghost is a separate change
- 2026-12-10 | review | low | time grid | The keyboard nudge (`KeyboardSelection.nudged`) still decides "multi-day" by elapsed time, the grid now by wall clock | no: the only event that differs (00:00 to 23:30 on the 25-hour day) fills its day, so the nudge moves it the same way in both
- 2026-12-10 | review | low | time grid | `CalendarMath.shift` cannot tell the two copies of the repeated hour apart | no: a wall-clock grid has the same limit everywhere
- 2026-12-10 | review | low | test | The menu bar test first built the ambiguous 02:30 directly, so it could pass without the fix | yes: it now starts from 01:00, which exists once
- 2026-12-10 | review | low | go to date | Comparing whole `DateComponents` to refuse week 53 was fragile | yes: checks only the week number
- 2026-12-10 | review | low | clean-up | `isoWeek` is now a one-line pass-through to `math.weekNumber` | no: keeping it leaves `SidebarView` untouched and the diff smaller
- 2026-12-10 | review | low | time grid | CodeRabbit: `CalendarMath.shift` dropped the seconds of an imported event (09:00:45 moved to 09:00:00) | yes: the seconds are added back; one test
- 2026-12-10 | review | low | time grid | CodeRabbit: the seconds were taken from UTC, so a zone with an old offset in seconds (Monrovia 1971) kept the wrong seconds | yes: the seconds are taken from the local minute
