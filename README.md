# Horion

A native macOS calendar in SwiftUI. It keeps what makes Notion Calendar good (a dense week grid, a keyboard-first command menu, a menu bar list) and has its own look: OLED black or Paper, ink instead of an accent colour, Geist in three sizes. The only other colours are your calendars'.

- **Views**: week, day and month. The hour scale fits the week's events and zooms from the gutter. Overlapping events indent and stack; nothing is folded into "+N".
- **One column**: search on top, then the agenda (now with Join and ⌘J, next, later, tomorrow), the small month and the list of calendars; or the search results, the open event or a new event.
- **Repeating events**: a move, resize, edit or delete asks "This event", "This and following" or "All events". The Repeat menu sets the rule. Rules that Horion cannot show are kept.
- **Reminders**: each reminder of an event shows a notification at the top right, over every app. It goes away after 10 min; a click opens the event. A call has Join (⌃⌘J) from 5 min before the start and stays until 10 min after it. Reminders of all-day events wait until the morning. macOS announces the events of its own calendars itself, so Horion shows those only when they have a call.
- **New invitations**: a new Google invitation shows once at the same place, with Yes, Maybe and No. Old ones never do, not even after the first sync.
- **Menu bar**: today's events in a native menu, with Join on each call.
- **Also**: a command menu for commands, events and dates; undo; week numbers; Meet with (teammates' busy blocks, demo data only).

Time format and the first day of the week follow System Settings > General > Language & Region. Reduce Motion (macOS or Horion's own setting) turns animations off.

## Install

The latest release, 1.1.1 (October 2026), is from when the app was named Calendr and is far behind `main`. Build the current app instead:

```sh
scripts/install.sh          # build this checkout, put it in /Applications, restart it
scripts/install.sh main     # the same with the latest origin/main, after the fast check passes
```

Horion was named Calendr. On first launch it moves Calendr's settings, Google accounts and cache once; macOS asks for calendar and Contacts access again.

## Run it

```sh
scripts/app.sh --build --demo                    # build, then the app on demo data
scripts/app.sh --demo --now "2026-09-30T16:00"   # demo data from another time
```

The demo week is fictional (Mon 28 Sep - Sun 4 Oct 2026, now Sun 15:10) and never reads or writes your settings. `scripts/app.sh` waits in one line with builds and tests and stops the app after 15 minutes. For a longer session, install the app (above) and run it from /Applications.

## Your calendars

**Through macOS (EventKit)**: add Google, iCloud, Exchange or CalDAV accounts in System Settings > Internet Accounts, then press "Allow access" in Horion. ⌘R asks macOS to re-sync. EventKit cannot add guests, send your reply or mail guests, so these calendars save at once.

**Google accounts directly**: Settings → Accounts → "Connect Google account" opens Google's sign-in in your default browser. A connected account can answer invitations, add guests and Meet links, and lets you choose whether guests get an email:

- A change that guests see waits as "Not sent yet". "Send update" mails them; "Save without sending" does not. "Update sent" shows only after Google saved the change.
- Delete of an event you organise asks whether to send a cancellation email.
- It syncs every 60 s, when the window becomes active and on ⌘R. macOS Calendar's copy of the same account is hidden while it is connected.
- Calendars you hide stay hidden, also after a restart. Calendars unticked on calendar.google.com start hidden.

Google sign-in needs an OAuth client ID (iOS type) in a gitignored `.env`: `HORION_GOOGLE_CLIENT_ID=<id>.apps.googleusercontent.com`. Without it, "Connect Google account" explains what is missing.

**Names from Contacts**: guests listed only by address get a name from Apple Contacts, then from Google contacts. Horion asks for Contacts access only when you press "Allow Contacts" (in the editor or in Settings → Contacts).

## Shortcuts

The tables match the code: `ReadmeTests` fails when they differ. Single keys work only when the caret is not in a text field.

### From any app

Change these in Settings → Shortcuts.

| Key | Action |
|---|---|
| `⌃⌘E` | Open the menu bar menu (press it again to close it) |
| `⌃⌘R` | Show or hide Horion |
| `⌃⌘J` | Join a call (only while a Join notification shows) |

### Move around

| Key | Action |
|---|---|
| `T` | Today |
| `J` | Next day, week or month |
| `K` | Previous day, week or month |
| `D` `W` `M` | Day, week, month |
| `2` `9` | 2 to 9 days |
| `.` | Go to date ("oct 12", "12.10.", "next friday", "w10") |
| `⌘B` `` ` `` | Show or hide the column |

### Events

| Key | Action |
|---|---|
| `C` | New event (at the cursor, or in the next free slot) |
| `⇥` `⇧⇥` | Select next, previous event |
| `↑` `↓` `←` `→` | Move the cursor (with an event open: to the event beside it) |
| `⇧↑` `⇧↓` | Longer, shorter cursor |
| `↩` | New event, edit title (a new event at the cursor; the title of the open event) |
| `⌘↩` | Save, send to guests |
| `⌥↑` `⌥↓` | Move by 15 minutes |
| `⌥←` `⌥→` | Move by a day |
| `⌘D` | Duplicate |
| `⌘C` `⌘X` `⌘V` | Copy, cut, paste |
| `⇧⌘C` | Copy free times (of the days on screen, 9 to 18, as text for a mail) |
| `⌫` | Delete |
| `⌘Z` | Undo |

### Find

| Key | Action |
|---|---|
| `⌘K` | Command menu |
| `/` `⌘F` | Search events |
| `⌘J` | Join the call |
| `F` | Meet with (demo data only) |
| `⌘,` | Settings |
| `⌘R` | Refresh |
| `?` | This sheet (every shortcut) |
| `esc` | Close what is open (one press, also in the search) |

### Not on the ? sheet

| Key | Action |
|---|---|
| `⌥⌘I` | Show or hide the column, second key |
| `⌘1` | Bring Horion to the front |

In the event editor, ⌘↩ sends the held update or saves a new event.

Mouse: drag on the grid to create (15 minute snap), drag an event to move it, drag its bottom edge to resize, double-click to edit the title, drag across the all-day lane to create an all-day event.

## How it is built

Swift 6 toolchain, macOS 15+, SwiftPM only: no Xcode project, no third-party packages.

```
Sources/HorionKit   Logic without UI: models, date math, layout, parsers, search, shortcuts, Google API types.
Sources/Horion      SwiftUI + AppKit app. AppModel owns the state; views are thin bindings.
  Store/             CalendarStore with EventKitStore, GoogleStore, CompositeStore (both together) and DemoStore.
  Services/          Google sign-in and APIs, Contacts, the fake Google server for tests.
  Views/             The window, menu bar and notifications. Theme.swift and Typeface.swift hold the design tokens.
Sources/HorionApp    Starts the app (three lines).
Sources/HorionHarness Offscreen snapshots and the speed check. Not in the app bundle.
Tests/               HorionKitTests (logic) and HorionTests (the app model on the demo week).
design/              The design system and the mockups of each design round.
```

The look is described in `design/design-system/`. Logic goes into `HorionKit` first, with tests: tests for named failures with results you can see, not tests that restate the code.

## Check a change

```sh
scripts/verify.sh --fast   # gates, build and tests (what CI runs on pull requests)
scripts/ui-check.sh        # real clicks and keys on the demo week, through Cua (takes the screen for about 5 minutes)
scripts/verify.sh          # also the app bundle, speed, launch time and the DMG
```

The rules for agents (one line for builds, what to check before a PR, real-input checks) are in `AGENTS.md`.

## Known gaps

- A new Google event with guests sends the invitations when you click away or press Return in the title, without asking.
- Deleting an invitation from someone else tells Google to notify, without asking.
- No check runs against a real Google, iCloud or CalDAV account. Tests use fixtures, fakes and the demo data.
- Existing all-day events cannot be dragged in the grid (use the right column).
- Tasks are plain events in their calendar; there is no completion state.
- The time zone is read at launch; changing it while running needs a relaunch.
- Older git history holds personal demo data from before the fictional week, among it one email address in two old test lines. The release and tag `v1.1.0` were deleted on 10 Dec 2026.
