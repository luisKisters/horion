# t3/horion-21-undo-repeating

- 2026-12-10 | review | medium | Google sync | Undo of a new Google repeating event deleted the series at Google but left its occurrences on the grid until the next sync (the saved copy has no series id) | yes: the delete looks up the series from the stored event
- 2026-12-10 | review | medium | saving your edits | Undo of a new event that got a Repeat rule after it was saved used the old copy, so only the first occurrence went | yes: undo reads the event as it is now
- 2026-12-10 | review | low | demo store | A new repeating demo event whose rule skips its own start day came back without a series id, so undo removed nothing | yes: the demo store gives back the series id directly
- 2026-12-10 | review | low | demo store | Undo of "All events" in the demo store puts the occurrences back without their rule, so the Repeat row shows "Repeats" instead of the rule | no: demo only; the demo store is the only store that undoes a series one occurrence at a time
- 2026-12-10 | review | low | macOS calendars | `EventKitStore.delete` returns without an error when the event is not in its cache, so "Could not undo" cannot show for that case | no: outside this ticket
- 2026-12-10 | review | medium | Google sync | Undo of one deleted Google occurrence still makes a new single event with the guests, so it lands on their calendars (without an email) | no: the ticket's "then" step (restore the real occurrence) is a follow-up
- 2026-12-10 | missed by check | high | saving your edits | Undo made a second series on real calendars | the tests undo only on the demo store, which keeps the rule on a restored event and makes no new series from it; the new Google store test sends the undo to a fake Google server
