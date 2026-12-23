# HORION-76, older Google events and busy times: findings

- 2026-12-23 | review | high | google sync | in the first version a calendar whose access changed from busy times to titles kept "Busy" for up to 90 days when that round failed | fixed: yes, before the PR; test `withMoreAccessTheTitlesCome`
- 2026-12-23 | review | high | google sync | in the first version a calendar that failed in the round after going back to the present kept its old events for good, also in the file | fixed: yes, before the PR; test `aFailingCalendarDoesNotKeepItsOldEvents`
- 2026-12-23 | review | medium | google sync | a repeating event made in an old week showed twice on its first day | fixed: yes, before the PR; test `aSeriesMadeInAnOldWeekIsThereOnce`
- 2026-12-23 | review | medium | google sync | a change of a series, a first sync or a full sync while old events were being read left old copies for 10 minutes | fixed: yes, before the PR
- 2026-12-23 | review | medium | google sync | a calendar that always fails stopped the reading of the time before it | fixed: yes, before the PR
- 2026-12-23 | review | medium | google delete | an old event still open in the panel after its time was let go was "deleted" only in Horion | fixed: yes, before the PR; test `anEventWhosePieceIsGoneIsStillDeleted`
- 2026-12-23 | review | medium | menu bar | a colleague's busy time would have shown as "Now" or "Next", and C would have skipped it | fixed: yes, before the PR
- 2026-12-23 | review | low | google sync | an event changed in Horion before the window counts as an ordinary one until its time is read again; deleted on the phone before that, it stays until the next full sync (90 days at most) | fixed: no, rare
- 2026-12-23 | review | low | google sync | a held change of an old event with guests cannot be sent after going back to the present; it is kept and can be sent when its time is on screen again | fixed: no, rare
- 2026-12-23 | HORION-76 | low | search | a search still finds only a year back from the day on screen, and older Google events only when their time was on screen | fixed: no, not asked for
- 2026-12-23 | HORION-76 | low | google sync | events more than 800 days ahead are not loaded | fixed: no, not asked for
