# Search in a large calendar (10x win hunt): findings

- 2026-12-25 | missed by check | high | search | With 12,000 events every typed letter stopped the app for half a second: every hit's notes were cleaned again, before the list was cut to 200, and all 200 rows were made at once | fixed: yes. Why missed: `tenThousandEventsAreFast` searched a word that nothing has, with a limit of 2 seconds
- 2026-12-25 | measurement | low | search | The first two letters still take 150 to 220 ms with 12,000 events, most of it SwiftUI making new rows | fixed: no, a list drawn by hand would be the next step
- 2026-12-25 | measurement | medium | Google sync | After each change of a Google event all events of the account are put in order again on the main thread: 72 ms with 12,000 events | fixed: no, needs its own ticket
- 2026-12-25 | measurement | medium | start | The saved events of a Google account are read on the main thread before the window shows: 320 ms with 12,000 events | fixed: no, needs its own ticket
- 2026-12-25 | review | medium | search | First version: two events with one id, as for a moment after a move, could hide a result | fixed: yes, before the PR, with a test
- 2026-12-25 | review | low | search | First version kept the words of all events after the search, also those of a removed account | fixed: yes, before the PR
- 2026-12-25 | review | low | search | A letter that thousands of events have only in hidden text (the Meet block) takes 0.35 s, once | fixed: no, before it was each letter
- 2026-12-25 | review | low | search | A plain emoji now finds the same one with a skin colour, too | fixed: no, it is better so
- 2026-12-25 | review | low | code | `search` and `similar` each put the closest events first | fixed: no, one by place in the list, one on the few that are left; a helper for both is longer
