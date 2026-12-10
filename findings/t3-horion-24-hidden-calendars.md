# t3/horion-24-hidden-calendars

- 2026-12-10 | missed by check | high | sidebar | Hidden calendars came back at every launch and Google-unticked calendars always showed | yes: the tests built the model once with a fixed calendar list and never relaunched or attached a calendar later
- 2026-12-10 | missed by check | low | Google sync | A hidden Google calendar also hid EventKit copies of its events | yes: the duplicate test only checked with every calendar shown
- 2026-12-10 | review | low | code | `hiddenCalendars` could still be set from outside, and the next store change would undo it | yes: `private(set)`
- 2026-12-10 | review | low | sidebar | Each eye click now runs a full store reload (EventKit window and search corpus are read again) | no: needed so EventKit copies of a hidden Google calendar appear; a click is rare
- 2026-12-10 | review | low | sidebar | A calendar toggled back to its default keeps a saved choice, so a later untick on calendar.google.com does not hide it | no: a choice by hand wins on purpose; small
- 2026-12-10 | review | low | settings | Saved choices for calendars that no longer exist stay in the settings | no: a few bytes; a reconnected account gets its choices back
- 2026-12-10 | review | low | code | `AppModel.swift` is over 500 lines (831 on main, +5 here) | no: said in the PR
- 2026-12-10 | review | low | Google sync | If macOS syncs the same Google calendar over CalDAV under an account name that is not the Google address, hiding the Google calendar shows the CalDAV copies | no: the ticket's rule; hide that macOS calendar too
- 2026-12-10 | review | low | Google sync | CodeRabbit: an event moved into a hidden Google calendar kept hiding its EventKit copy until Google answered the move | yes: `local()` moves the UID to the new calendar at once; new test
- 2026-12-10 | review | medium | sidebar | The sidebar list (`CalendarList`) does not redraw when a Google account connects or its calendars arrive while the app runs: new calendars are missing until the sidebar is drawn again (⌘B twice) | no: older than this PR, its own ticket (one line: read `model.storeVersion` in `CalendarList`)
