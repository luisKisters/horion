# HORION-89, undo and this Mac's calendars: findings

- 2026-12-23 | review-data 4 | high | undo | undo of a deleted invitation made a new event of my own with all its guests on it | fixed: yes, the deleted event itself is confirmed again; if Google refuses, Horion says so and copies nothing; tests `undoOfADeleteEmailsNobody`, `anInvitationIsNeverCopied`
- 2026-12-23 | review-model 4 | high | undo | undo of a move wrote guests that still waited for "Send update" | fixed: yes; test `undoOfAMoveLeavesUnsentGuestsUnsent`
- 2026-12-23 | review-data 8 | high | macOS calendars | every edit wrote every field: "Out of office" became Busy, and an event without a time zone got one | fixed: yes, only what changed is written; test `anEditSetsOnlyWhatChanged` (time zone; EventKit keeps "Out of office" only in a real calendar)
- 2026-12-23 | review-data 9, review-model 3 | medium | undo | "Could not undo" after an event of this Mac's calendars got a new time, because its id has the time in it. No check saw it: the demo store keeps ids | fixed: yes, undo knows the new id; tests with a store that changes ids
- 2026-12-23 | review-data 10 | medium | quit | quitting right after a delete could lose it | fixed: yes, quit waits for the delete; no test, it needs a real calendar
- 2026-12-23 | review-data 11 | low | contacts | Google contacts were not read again after a failed first read | fixed: yes; test `contactsAreReadAgainAfterAFailure`
- 2026-12-23 | review-data 12 | medium | privacy | answers from Google stayed in the disk cache after "Remove account" | fixed: yes, nothing is kept on disk any more, and removing an account clears what older versions left
- 2026-12-23 | HORION-89 | low | macOS calendars | undo of one deleted event of this Mac's calendars still makes a new event without its guests and without "Out of office" | fixed: no, macOS offers no way to bring the old one back
- 2026-12-23 | review | high | google | in the first version a slow answer could crash Horion once 50 more requests had been sent meanwhile | fixed: yes, before the PR; test `theRequestLogKeepsTheLastOnes`
- 2026-12-23 | review | high | undo | in the first version undo of a move while an invitation was being sent took the new guest off again | fixed: yes, before the PR; test `undoOfAMoveKeepsGuestsTheStoreHas`
- 2026-12-23 | review | medium | undo | delete, undo and delete again within a second could show the event until the next sync | fixed: yes, before the PR; test `undoAndDeleteAgainWhileTheDeleteIsOnItsWay`
- 2026-12-23 | review | low | undo | when the network goes away between a delete and its undo, Horion says why the event is still deleted, but a second Cmd-Z does not try again | fixed: no, rare; Google keeps deleted events in its bin for 30 days
- 2026-12-23 | review | low | undo | undo of a delete and then of a move, both within the second before Google answered, sends the move to an event that is still deleted | fixed: no, the order of writes is HORION-67's part
