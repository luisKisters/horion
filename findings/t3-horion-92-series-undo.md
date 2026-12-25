# HORION-92, undo for All events, This and following and Change all: findings

- 2026-12-23 | review | high | undo | the first version looked for the change by event: after a refused change Cmd-Z undid an older one | fixed: yes, before the PR, each change has its own id; test `aRefusedChangeHasNothingToUndo`
- 2026-12-23 | review | high | undo | the first version lost or reordered an undo that came before Google had answered | fixed: yes, before the PR, it waits in line behind the change; tests `twoChangesAreUndoneOneAfterTheOther`, `googleHasTheSeriesAsItWas`
- 2026-12-23 | review | high | undo | an undo of "This and following" that failed halfway lost all later days | fixed: yes, before the PR, the second series goes last; test `anUndoThatFailsLosesNothing`
- 2026-12-23 | review | high | undo | the old guest list went back with old replies: who had said yes was asked again | fixed: yes, before the PR; test `repliesSinceTheChangeStay`
- 2026-12-23 | review | medium | macOS calendars | undo was offered for series with guests, with days changed alone more than a year ago, and wrote the time also when only words had changed | fixed: yes, before the PR
- 2026-12-23 | HORION-92 | medium | macOS calendars | a change to "This and following", and changes to series with guests, with days of their own or older than three years cannot be undone: macOS does not tell what it does to such days | fixed: no, the toast says so
- 2026-12-23 | HORION-92 | low | macOS calendars | undo of a delete of all events makes the series again, as before: it has the same days, but is a new one | fixed: no, macOS has no way to bring the old one back; only offered for series without guests and without days of their own
- 2026-12-23 | review | low | macOS calendars | before such a change up to four years of one calendar are read on the main thread | fixed: no, not measured, it needs a real calendar
- 2026-12-23 | review | medium | undo | a day renamed or deleted alone after the change showed its old state after the undo | fixed: yes, before the PR; test `aDayChangedSinceStaysAsItIs`
- 2026-12-23 | review | medium | undo | a change whose answer was lost on the way could not be undone, and nobody said so | fixed: yes, before the PR; test `aLostAnswerCanBeUndoneToo`
- 2026-12-23 | review | low | google | taking a Meet link off was sent in a way that Google may ignore | fixed: yes, before the PR, it is sent as null
