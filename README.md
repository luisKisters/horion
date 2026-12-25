# Horion

A native macOS calendar for Google Calendar and the calendars of your Mac. It has what makes Notion Calendar good: a dense week, a command menu and keys for everything, and a list in the menu bar.

- **Look**: Dark, Light, or as macOS does. The only strong colours are those of your calendars.
- **Views**: day, week, month, and 2 to 9 days side by side. Swipe sideways through the days, or up and down through the month, without an end. A line shows where a new month begins.
- **One column**: the search is on top. Under it are today's events, what comes next, the small month and your calendars. An open event, a new event or the search results take their place.
- **New event from a sentence**: type "Lunch with Maya tomorrow 13:00 1h" as the title. Horion shows the day and time it read, Return takes them. English and German.
- **Repeating events**: a change of time or a delete asks "This event", "This and following" or "All events". A new title changes one event and offers "Change all".
- **Undo**: ⌘Z takes back a new, moved or deleted event, and most changes of a whole series.
- **Reminders**: they show at the top right, over every app, for 10 minutes. A reminder in the last hour before a call stays until you join, at most until 10 minutes after the start. Join shows from 5 minutes before it. macOS announces the events of its own calendars; Horion adds only the calls.
- **Invitations**: a new Google invitation shows once in the same place, with Yes, Maybe and No. In the column it waits for your answer.
- **Copy free times**: ⇧⌘C copies the free times of the weekdays on screen, 9 to 18, as text for a mail.
- **Second time zone**: its hours stand beside your own. Choose it in Settings.
- **Menu bar**: the event that runs or comes next, and a menu with the next days and Join for today's calls.

The time format follows macOS, and so does the first day of the week until you choose one in Settings. "Reduce motion" of macOS turns the animations off.

## Install

The latest release, 1.1.1 (October 2026), is from when the app was named Calendr and is far behind `main`. Build the current app instead:

```sh
scripts/install.sh          # build this checkout, put it in /Applications, restart it
scripts/install.sh main     # the same with the latest origin/main, after the fast check passes
```

A build needs a Google client ID (type iOS) for the sign-in. Put `HORION_GOOGLE_CLIENT_ID=<id>.apps.googleusercontent.com` into `.env`, which git ignores. Without it Horion shows only the calendars of this Mac.

`scripts/install.sh` signs Horion with the Developer ID certificate of this Mac, when there is one. Without it macOS asks for the Keychain password again after every install.

On first launch Horion takes over the settings and Google accounts of Calendr. macOS asks for calendar and Contacts access again.

## Run it

```sh
scripts/app.sh --build --demo                    # build, then the app on demo data
scripts/app.sh --demo --now "2026-09-30T16:00"   # demo data from another time
```

The demo week is made up (28 Sep to 4 Oct 2026) and never touches your settings. `scripts/app.sh` waits for running builds and tests, and stops the app after 15 minutes. For longer use, install it.

## Your calendars

**First launch**: press "Continue with Google" and sign in in your browser. "Look for accounts on this Mac" lists the Google accounts that macOS knows, so you need not type the address. If Google does not let you in, press Cancel in Horion: then "Use the calendars of this Mac" appears.

**Google**: add more accounts in Settings → Calendars. Horion syncs every minute, when its window becomes active and on ⌘R. Calendars that are unticked at Google start hidden; turn them on in the same place. You can answer invitations, invite guests and add a Meet link. Guests get an email only when you say so:

- A new event or a change with guests has "Send invite" or "Send update", and "Save without sending".
- Deleting an event that you organise asks whether the guests get an email. For a repeating event that is a switch, off at first.

**Calendars of this Mac**: iCloud, subscriptions and others from the Calendar app. Turn them on in Settings → Calendars; macOS then asks for permission. An account that is connected through Google shows only once. In these calendars Horion cannot invite guests or answer invitations.

**Names from Contacts**: guests get their names from Apple Contacts, then from Google contacts. Horion reads Apple Contacts only after you allow it in Settings → Calendars or in the guest list.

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
| `⇧⌘C` | Copy free times |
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

Mouse:

- Drag on empty time makes an event; a double-click does too. Drag across the all-day row makes an all-day event.
- Drag an event to move it, also in the month and into or out of the all-day row. With ⌥ held you drag a copy. Drag an edge to make it longer or shorter.
- Double-click an event to edit its title. Right-click it for its menu.
- Drag the hours on the left to make them taller or shorter. A double-click there fits the week again.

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
design/              The design system, one mockup of the app as it is now, and the decisions of each round.
```

The look is described in `design/design-system/`. Logic goes into `HorionKit` first, with tests.

## Check a change

```sh
scripts/verify.sh --fast   # gates, build and tests (what CI runs on pull requests)
scripts/ui-check.sh        # real clicks and keys on the demo week, through Cua (about 5 minutes, when nobody touched the Mac for 5)
scripts/verify.sh          # also the app bundle, speed, launch time and the DMG
```

The rules for agents are in `AGENTS.md`.

## Known gaps

- No check runs against a real Google, iCloud or CalDAV account. Tests use fixtures, fakes and the demo data.
- In the calendars of this Mac, a new time or repeat rule for a whole series cannot be undone, and no change to "This and following". Some deletes of a series cannot either, for example with guests. The message says so.
- Older git history holds personal demo data from before the fictional week, among it one email address in two old test lines.
