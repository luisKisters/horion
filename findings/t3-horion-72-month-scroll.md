# HORION-72, month view: findings

- 2026-12-23 | review | high | month view | after a change of view the display link of the new view could be taken away with the old one: every move would then jump | fixed: yes, only the view that set it clears it (seen in the code, not in the running app)
- 2026-12-23 | review | high | keyboard | arrows and Tab skipped events that are on screen but outside the month in the title | fixed: yes; test `keysStartFromWhatIsOnScreenInAScrolledMonth`
- 2026-12-23 | review | medium | keyboard | the first arrow key scrolled back to today when only the month was the same | fixed: yes; same test
- 2026-12-23 | review | medium | week view | with weekends hidden, a Saturday event opened from the month view was not on the grid | fixed: yes; test `aHiddenWeekendComesBackForAnEventOpenedFromTheMonth`
- 2026-12-23 | review | medium | month view | W or D after a scroll opened days that had not been on screen; M from the week of 28 September opened September under the title October | fixed: yes; test `changingTheViewStaysNearWhatIsOnScreen`
- 2026-12-23 | review | low | month view | the hover colour could stay on another event while the weeks moved | fixed: yes
- 2026-12-23 | review | low | month view | needless properties and a dummy style | fixed: yes, removed
- 2026-12-23 | review | low | month view | a week could be put together from the seven day layouts, without a cache of its own | fixed: no, it would work out the overlaps of six weeks on every jump, and a jump is the slowest step already
- 2026-12-23 | review | low | month view | a simpler rule than the Thursday of the third row would do for the title | fixed: no, the title would change a week later than most days on screen do
- 2026-12-23 | picture check | low | time grid | the now line lay between two pixels and looked grey | fixed: yes
- 2026-12-23 | measurement | low | speed check | a jump to another month without animation takes 26 ms (p95) on the MacBook Air, 22 before; the limit of 16.7 was missed before too | fixed: no, J and K glide at 2 ms a frame and do not take this path
