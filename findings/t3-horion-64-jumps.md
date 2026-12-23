# HORION-64, jumps to another week or month: findings

- 2026-12-23 | profile | high | mini month | every step rebuilt 42 day buttons, 95 numeral views and 6 size readers, 5 ms of a jump on the MacBook Air | fixed: yes, one surface with drawn numerals; the buttons for VoiceOver and the checks are built only when asked for
- 2026-12-23 | profile | medium | week view | `reload()` set `strip` anew each time, so all 15 drawn days, their headers and all-day cells ran again instead of the 7 new ones | fixed: yes
- 2026-12-23 | HORION-68 | medium | event index | since #97 each jump also let go of the days far away (month model 1.6 to 4.0 ms) | fixed: yes, it follows after the jump
- 2026-12-23 | measurement | low | week view | drawing the days beside the view later made a week's step slower (24 to 27 ms), because a step uses those days | fixed: no, idea dropped
- 2026-12-23 | review | high | event index | in the first version an event moved 120 days away was gone until the next background read | fixed: yes before the PR; test `anEventMovedMonthsAwayStaysKnown`
- 2026-12-23 | review | medium | mini month | the tooltip and the hover kept the old date when another month came in under the pointer | fixed: yes, the cell is kept, not the date
- 2026-12-23 | review | medium | mini month | VoiceOver would have lost the full date of a day | fixed: yes, before the PR
- 2026-12-23 | review | low | speed check | the timer could do the follow-up before it was measured | fixed: yes
- 2026-12-23 | HORION-64 | medium | speed check | why no check saw the slowdown | the full check stopped at the speed limit since before #97, so a slower number looked like the known failure
- 2026-12-23 | review | medium | event index | an event over several days, deleted elsewhere, could come back when its far first days were let go | fixed: yes, before the PR; test `aLongEventDeletedElsewhereDoesNotComeBack`
- 2026-12-23 | review | low | mini month | today's mark slid across the days when the month changed | fixed: yes, before the PR
- 2026-12-23 | review | low | mini month | whether the tooltip shows again on the next day without leaving the days, and Tab with Full Keyboard Access, were not tried by hand | fixed: no, open
