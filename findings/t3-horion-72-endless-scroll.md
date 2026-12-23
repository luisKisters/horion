# HORION-72, week and day view: findings

- 2026-12-23 | review | high | time grid | Esc after the strip had moved under a drag left a second copy of the event in the all-day lane, or took an all-day event out of it | fixed: yes, only the lane on screen knows the drag; test `escAfterAnEdgeScrollLeavesEverythingWhereItWas`
- 2026-12-23 | review | high | time grid | an event taken near the left or right edge and dragged straight down scrolled the week and changed its day | fixed: yes, the edge counts only after a move towards it; test `anEventTakenAtTheEdgeAndDraggedDownStaysOnItsDay`
- 2026-12-23 | review | high | time grid | a drag whose view goes away (the lane folds, M is pressed) never ended and kept scrolling | fixed: yes, the lane keeps its view, a mode change ends the drag, a mouse-up cleans up
- 2026-12-23 | review | medium | all-day lane | the title of an all-day event did not change on the lane while it was typed | fixed: yes
- 2026-12-23 | review | medium | keyboard | an arrow or Tab on to a Saturday event turned "hide weekends" off for good | fixed: yes, they skip hidden days; test `arrowsSkipAHiddenWeekend`
- 2026-12-23 | review | medium | time grid | an event opened from the agenda, a new date from the date picker and "Show the day" could lead to a hidden weekend | fixed: yes, the weekend is shown again and a line says so
- 2026-12-23 | review | medium | time grid | scrolling the hours right after J stopped the week halfway | fixed: yes, the step goes on; test `scrollingTheHoursDuringAStepLetsItFinish`
- 2026-12-23 | review | medium | time grid | T right after a flick could be ignored | fixed: yes; test `aStepRightAfterAFlickWins`
- 2026-12-23 | review | low | time grid | the strip could stay between two days when a sheet opened under resting fingers | fixed: yes
- 2026-12-23 | review | medium | time grid | an all-day event dropped late in the day was cut at midnight | fixed: yes, only the preview ends there
- 2026-12-23 | review | low | time grid | unused: `flatOverlay`, `mateEvents`, `todayIndex`, `CalendarMath.step` and `queryRange`, a fade written twice, a needless parameter | fixed: yes, removed
- 2026-12-23 | review | low | event painter | `EventPainter.draw(dayView:)` and `Ink.dayDivider` have no use any more | fixed: no, HORION-69 is changing that file now
- 2026-12-23 | measurement | medium | time grid | pictures at half points were drawn again on every frame (6 per frame) | fixed: yes, the strip moves on whole pixels: one picture per new day
- 2026-12-23 | measurement | medium | mini month | half of the time of a frame with a new day went into the mini month | fixed: yes, it follows in a frame of its own
- 2026-12-23 | measurement | low | speed check | a jump to a far week takes 19 ms (p95 23) on the MacBook Air; `next` before this change took 17 (p95 23), over the 16.7 ms limit already | fixed: no, a step with J glides and does not take this path
- 2026-12-23 | missed by check | medium | tests | three scroll tests failed on GitHub only: its machines have Reduce Motion on, so every move ends at once; this Mac has it off, so `verify.sh` could not see it | fixed: yes, `GridScroll.reducesMotion` is set by the tests, and Reduce Motion has a test of its own
