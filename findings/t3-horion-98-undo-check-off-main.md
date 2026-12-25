# HORION-98, the undo check of this Mac's calendars off the main thread: findings

- 2026-12-23 | missed by check | high | macOS calendars | before a change or delete of a series up to four years of one calendar were read on the main thread | fixed: yes. The speed checks run on demo data, and the review of HORION-92 rated it low because nobody could measure it without a real calendar. Now the code stops if that list is read on the main thread
- 2026-12-23 | HORION-98 | medium | macOS calendars | a change of time or rule for all events has no undo there any more: to know if it is sure, the whole series would have to be read before the change | fixed: no, on purpose, the toast says so
- 2026-12-23 | review | high | undo | an undo during the check could not stop the delete: a series with a day changed alone was gone for good | fixed: yes, before the PR, the delete then never begins; test `anUndoStopsADeleteThatWaits`
- 2026-12-23 | review | medium | undo | a daily series older than 21 months always lost its undo: the list of the rule's days stopped at 1000 | fixed: yes, before the PR; test `onlyASeriesWithoutItsOwnDaysIsSure`
- 2026-12-23 | review | medium | quit | a quit during a slow check could lose the delete | fixed: yes, before the PR, at quit the check is left out; one year that is being read still has to end
- 2026-12-23 | review | medium | undo | a rename just before the delete could be missing after the undo | fixed: yes, before the PR, the series is read again after the check
- 2026-12-23 | review | low | undo | a series that another device had just deleted, or a delete that failed, kept its offer of undo | fixed: yes, before the PR
- 2026-12-23 | review | low | undo | Cmd-Z in the moment after the offer is taken back undoes the change before it | fixed: no, the toast says at that moment that this delete cannot be undone, and other changes without undo behave the same
- 2026-12-23 | review | low | undo | the message that undo is gone can replace the message of a newer change; Cmd-Z still works for that one | fixed: no, else nobody would learn that the delete is final
