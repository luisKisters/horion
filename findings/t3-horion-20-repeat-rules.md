# Findings: t3/horion-20-repeat-rules

- 2026-12-10 | missed by check | high | Google sync | G2: rule writes dropped COUNT, BYDAY=1MO, BYMONTHDAY, BYSETPOS and skipped dates | yes. The tests only used rules that the four fields can hold, so nothing could fail. New tests use rules the fields cannot hold.
- 2026-12-10 | review | high | Google sync | Skipped dates were lost on the second rule change: the store caches the menu's rule, which has no dates | yes: the Repeat menu's new rule takes the series' dates (`writeRule`), with a test
- 2026-12-10 | review | medium | event panel | A Google instance whose series rule is not loaded yet had an editable Repeat row, so a step could overwrite an unknown rule | yes: `CalendarEvent.ruleEditable` is false until the rule is known
- 2026-12-10 | review | medium | Google sync | The count for "this and following" on a COUNT series can be off: Google's instances list leaves out EXDATE dates, filters by the current start and not `originalStartTime`, and an all-day series in a zone east of the Mac can count the edited day | no: rare cases, a bigger change; said in the PR
- 2026-12-10 | review | low | macOS calendars | Only the first EventKit rule is checked; an event with two rules shows as editable | no: EventKit events with two rules are very rare
- 2026-12-10 | review | low | macOS calendars | Not tested: Calendar.app may save plain "Monthly" with a day of the month; such a rule now shows as "Custom rule", read-only, with no link | no: needs a real iCloud calendar to check
- 2026-12-10 | review | low | macOS calendars | Not tested: EventKit "this and following" on a COUNT rule may start the count again (G8 for macOS calendars) | no: EventKit splits the series itself; out of this ticket
- 2026-12-10 | review | low | event panel | "Edit in Google Calendar" is not a keyboard stop, and it also shows to guests who cannot edit | no: small; a design question
- 2026-12-10 | review | low | Google sync | A rule that Horion cannot read at all (FREQ=HOURLY, only RDATE lines) is not ended by "this and following" | no: Google Calendar does not make such rules
- 2026-12-10 | review | low | Google sync | Pre-existing: undo of a deleted single occurrence calls create with the series rule (HORION-21); it now also copies COUNT and the skipped dates | no: HORION-21
- 2026-12-10 | review | low | Google sync | Not sure: after "all events" moves the time of day, EXDATE lines keep the old time and may no longer match | no: pre-existing, not checked against Google
- 2026-12-10 | review | low | code | `EventKitStore.swift` grows from 495 to 511 lines | no: split left out to keep the diff small while other PRs change files nearby; said in the PR
- 2026-12-10 | review | low | code | `RRule.ended`, `counted` and `hasCount` each split a rule line by ";" | no: three short functions read more clearly than one shared helper
