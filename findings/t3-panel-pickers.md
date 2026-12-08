# t3/panel-pickers

- 2026-12-08 | review | high | repeat menu | Every ‹ › step on a custom repeat row saved at once and told guests: six steps sent six update emails | yes: the steps are held while the menu is open and written once when it closes
- 2026-12-08 | review | high | Google sync | A "this and following" rule change cached the new rule for the old series, so its earlier occurrences showed it | yes: the old series' rule is read again
- 2026-12-08 | review | high | Google sync | After a "this and following" split, later steps in the open menu patched the old series again (until the next sync) | yes: the held rule makes one write per menu; a second edit before the sync can still split the old series again, not fixed (needs the new series id from the insert)
- 2026-12-08 | review | medium | repeat menu | The rule question opens only when the series has occurrences before and after this one; a change on the last occurrence goes to all | no: same rule as main's delete dialog (`deleteOffersFollowing`), kept the same
- 2026-12-08 | review | medium | repeat menu | BYDAY comes from the app's time zone, not the event's: an event late Thursday in New York is "Weekly on Fri" from Berlin | no: needs the event zone in `RepeatRules`, its own ticket
- 2026-12-08 | review | medium | time zone | Changing the zone keeps the moment (10:00 Berlin becomes 04:00 New York); Google and Calendar.app keep the clock time | no: a product decision for Luis
- 2026-12-08 | review | low | time zone | UTC and Etc/* zones are not in the list | no: small, later
- 2026-12-08 | review | low | time zone | On a DST changeover day the list (start of day) and the button (event start) can show different offsets | no: small, later
- 2026-12-08 | review | low | demo store | A "this and following" split ends the old demo series at midnight of the day before | no: demo only
- 2026-12-08 | review | low | repeat menu | A custom step that drops the shown occurrence (every 2 weeks) leaves the panel on an event without its rule after "All events" | no: found while testing the fix, its own ticket
- 2026-12-08 | review | low | panel | Unused `.sparkle` icon after "Find a new time" went; redundant `canEdit` in the guest card stop | yes
- 2026-12-08 | review | low | panel | Duplicate repeat-rule closures between the menu view and its keyboard choices; `PanelText.listLength` near `editorDuration` | no: small, keeps each readable
- 2026-12-08 | review | low | code | `PanelV4State.swift` is over 500 lines (it was 547 on main) | no: said in the PR
