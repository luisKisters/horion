# Horion

A native macOS calendar in SwiftUI. It keeps what makes Notion Calendar good (a dense week grid, a keyboard-first command menu, a menu bar list) and has its own look.

- **Look**: the locked v11 design in `design/design-system/` (`Theme.swift` holds its tokens). OLED black surfaces with an ink ramp and no accent colour (selection and today are inverted ink), Paper as the light theme, `live` red only for now. Geist (bundled, SIL OFL 1.1) for all UI text in three sizes, 15 / 12 / 11, with tabular figures for every time. The only other colours are your calendars'.
- **Views**: week, day and month; an hour scale that fits the week's events and zooms from the gutter; an all-day section with two lanes, "+N more" and an expand button.
- **Events**: overlapping events in the v11 cascade (a later event indents 12 pt and is drawn on top, one that starts within a title line takes the right half; nothing is folded into "+N"). Blocks have a flush 3.5 pt bar, a tint and fitted text. My reply shows on every block: not answered is a fill with an outline, maybe is a 5 pt hatch, declined is faded and struck.
- **Right column** (320 pt, its header button or ⌥⌘I; selecting an event or searching shows it): the search field on top, then Today (now, up next with a filled Join button and ⌘J, later today), search results grouped by day, the selected event, or a new event.
- **Repeating events**: a move, resize or edit asks "This event", "This and following" or "All events" ("This and following" only where it differs from the other two). Delete asks the same. The Repeat menu sets the rule.
- **Meeting notifications**: each reminder on an event with a call shows a notification at the top right, over every app. From 5 min before the start until 10 min after it, the notification has Join (⌃⌘J). A Join notification also comes 1 min before a call when no reminder is that close. Settings → General → Notifications turns them off.
- **Menu bar**: a real `NSStatusItem` with a native `NSMenu` (system font, on purpose). Each of today's rows with a call has a Join button and the call's logo (Google Meet, Zoom, or a video glyph).
- **Also**: a command menu for commands, events and dates; undo pills; Meet with (teammates' busy blocks, demo data only).
- **Stores**: your Google, iCloud and local calendars through EventKit; Google accounts also directly through the Google Calendar API (`CompositeStore` joins the two); or fictional demo data (`DemoStore`). Tasks are an ordinary calendar: its entries are plain events, titles as they arrive.

Time format (12 or 24 hour) and the first day of the week follow System Settings > General > Language & Region. Demo mode pins 24-hour time and a Monday week start so the tours are deterministic. The demo never reads or writes your settings.

Motion follows one curve and four durations (120 / 180 / 260 / 300 ms) and collapses to instant under System Settings > Accessibility > Reduce Motion or Horion's own Settings override. No third-party packages. SwiftPM only.

Priorities, in order: 1) it works, 2) it is fast, 3) it looks like the locked design, 4) the UX is thought through (keyboard-first, every action reachable from mouse and keyboard).

## Install

The latest release is 1.1.1 (2 Oct 2026), from when the app was named Calendr: download `Calendr.dmg` from the [latest release](https://github.com/luisKisters/horion/releases/latest), open it and drag the app onto Applications. It is Developer ID signed and notarized. It is far behind `main`; to run the current app, build it (below).

Horion asks for calendar access. Without it you see an empty state with a shortcut to System Settings > Privacy & Security > Calendars. A Google account connected in Settings → Accounts works without calendar access.

Horion was named Calendr. On first launch it moves Calendr's settings, Google accounts, Keychain tokens and cache once (`LegacyMigration.swift`); macOS asks for calendar and Contacts access again. `scripts/install.sh` also quits old Calendr builds.

## Run it

```sh
scripts/install.sh                     # build this checkout, replace /Applications/Horion.app, restart it
scripts/install.sh main                # the same with the latest origin/main
scripts/app.sh --build --demo          # build, then the app on demo data, clock pinned to Sun 4 Oct 2026 15:10
scripts/app.sh --demo --now "2026-09-30T16:00"   # demo data with another pinned time (Europe/Berlin)
```

Agents start builds, tests, tours and the app only through the scripts (see `AGENTS.md`): they wait in one line (`scripts/queue.sh`).

`scripts/build-app.sh` builds release, assembles `build/Horion.app` and ad-hoc signs it (`codesign --force --sign -`). Info.plist gets the bundle id `com.luiskisters.horion`, the category productivity, `NSCalendarsFullAccessUsageDescription` and `NSContactsUsageDescription`. The Contacts text is required: without it macOS stops the app when it asks for Contacts.

To build a distribution release, use a Developer ID certificate and a saved `notarytool` keychain profile:

```sh
SIGNING_IDENTITY='Developer ID Application: Your Name (TEAMID)' \
NOTARY_PROFILE='your-notarization-profile' scripts/make-dmg.sh
```

This enables the hardened runtime and a secure signing timestamp, notarizes and staples the app, then signs, notarizes and staples `dist/Horion.dmg`. The script checks Apple's acceptance, both tickets, Gatekeeper, the mounted app signature and a demo launch. Without these variables, builds stay ad-hoc signed.

### Google and Apple calendars through macOS

Horion reads calendars through EventKit, so anything macOS knows about shows up, grouped by account in the sidebar:

- **Google**: System Settings > Internet Accounts > Add Account > Google, sign in, keep "Calendars" on.
- **iCloud / Exchange / CalDAV**: same place.
- **On My Mac**: calendars created locally in Calendar.app.

Then launch Horion and press "Allow access". It refreshes when macOS reports a change (`EKEventStoreChanged`). ⌘R asks macOS to re-sync remote sources. Edits are written back through the account; typing is debounced into one save. Read-only calendars (holidays, subscribed, shared read-only) show no edit controls and cannot be dragged.

What EventKit cannot do: it has no API to add guests, it cannot send your reply (Going? is read-only), and it cannot choose whether guests get an email. So edits to an event with guests save at once, with no "Send update".

Horion reads the organizer, each guest's role and answer, and your own answer (an invitation you have not answered is "no reply"; your own events count as accepted). It reads every alarm at or before the start as a reminder; saving rewrites those alarms only when the reminders changed, and alarms at an absolute date or after the start are left alone. Delegating an invitation reads as not going; rooms and resources are not guests. The call link (Google Meet, Zoom, Teams and other known meeting hosts) comes from the event's URL, else from its notes or its location. Only a call gets Join; a website in the URL field is a plain link.

### Google accounts through the Google Calendar API

Settings → Accounts → "Connect Google account" signs in with Google in the system web sheet (`ASWebAuthenticationSession`, OAuth 2.0 with PKCE, no client secret) and keeps one refresh token per account in the Keychain.

- A connected account writes your reply (a PATCH of your own attendee entry only), guests and new Meet links (`conferenceDataVersion=1`).
- The editor chooses whether guests get an email: "Send update" is `sendUpdates=all`; "Save without sending" and "Delete event ▾ without email" are `none`. A change that guests see waits as "Not sent yet" until you choose.
- It syncs every 60 s, when the window becomes active and on ⌘R, with Google's sync tokens (a 410 answer starts a full sync). It caches calendars and events in `~/Library/Application Support/Horion/google/`.
- It reads the account's contacts and "other contacts" (People API, read only) for names and guest suggestions.
- macOS Calendar's copy of the same account is hidden while it is connected: by address, and per event by iCalUID. iCloud and local calendars keep coming through EventKit.
- Moving an event to another calendar of the same account uses Google's `move` (same event, guests and Meet link). Moving it to a macOS Calendar calendar or another account is refused.
- A pasted call link that is not a new Meet is kept in the location (or at the end of the notes): Google only takes `conferenceData` it creates itself.
- Undo puts a deleted Google event back without emailing anyone. Deleting a whole Google series has no undo.
- When Google refuses the refresh token (revoked or expired), Settings → Accounts shows "Connect again". Remove revokes the token at Google, then deletes the cache and the Keychain item.

This needs an OAuth client ID (iOS type), which the repository does not contain (see "Setting up a Mac"). `scripts/build-app.sh` writes the ID and its reversed-client-ID URL scheme into Info.plist. Without it, "Connect Google account" explains that a client ID is needed and does nothing else. Tests, snapshots and the tours never reach Google: they answer from JSON fixtures and an in-memory fake server (`DemoGoogleServer`).

### Names from Contacts

Guests that an event lists only by their address get a name from Apple Contacts, then from Google contacts, else the address stays bare (display only: the event keeps what the server sent). The editor counts them in "N without a name · Allow Contacts". That button, the guest menu's last row and Settings → Contacts ask macOS for Contacts access once (`NSContactsUsageDescription`, the `addressbook` entitlement). Once allowed, the guest field also suggests people from Contacts. After a "Don't Allow" the same buttons open System Settings → Privacy → Contacts. Demo, snapshot and test runs use a fake Contacts book and never touch `CNContactStore`.

## Shortcuts

The keys come from the code: `ShortcutsSheet.all` (the ? sheet, also on Settings → Shortcuts), `GlobalShortcut` and `ShortcutResolver`. `Tests/HorionTests/ReadmeTests.swift` fails when this table and the code differ. Single keys work only when the caret is not in a text field.

### From any app

You can change these three in Settings → Shortcuts.

| Key | Action |
|---|---|
| `⌃⌘E` | Open the menu bar menu (press it again to close it) |
| `⌃⌘R` | Show or hide Horion |
| `⌃⌘J` | Join a call (only while a Join notification shows) |

### Move around

| Key | Action |
|---|---|
| `T` | Today |
| `J` `→` | Next period (`→` moves the selection when an event is selected) |
| `K` `←` | Previous period (`←` moves the selection when an event is selected) |
| `D` `W` `M` | Day, week, month |
| `.` | Go to date ("oct 12", "12.10.", "next friday", "2026-12-24") |
| `⌘B` `` ` `` | Sidebar |

### Events

| Key | Action |
|---|---|
| `C` | New event at the next free slot (the selected slot, if there is one) |
| `⇥` `⇧⇥` | Select next, previous event |
| `↑` `↓` `←` `→` | Move the selection |
| `↩` | Edit the title |
| `⌥↑` `⌥↓` | Move by 15 minutes |
| `⌥←` `⌥→` | Move by a day |
| `⌫` | Delete |
| `⌘Z` | Undo (create, move, resize, delete; not while typing) |

### Find

| Key | Action |
|---|---|
| `⌘K` | Command menu |
| `/` | Search events |
| `F` | Meet with (demo data only) |
| `⌘,` | Settings |
| `?` | This sheet (every shortcut) |
| `esc` | Close, then deselect |

### Not on the ? sheet

| Key | Action |
|---|---|
| `⌘F` | Search events |
| `⌥⌘I` | Show or hide the right column |
| `⌘J` | Join the call of the right column's lead card |
| `⌘R` | Refresh calendars |
| `⌘1` | Bring Horion to the front |

In the event editor, ⌘↩ sends the held update, or saves a new event. In the repeating-event dialogs, ← → or A D move between the buttons, ⇥ and ⇧⇥ wrap, and ↩ takes the focused one.

Search lives at the top of the right column: while it has text, the matches replace Today, grouped by day; ↩ opens the first one, esc leaves the field, a second esc (with nothing selected) clears it.

Mouse: click an empty slot to select it, drag on the grid to create (15 minute snap), drag an event to move it across days, drag its bottom edge to resize, double-click to edit the title, drag across the all-day lane to create an all-day event.

## How it is built

```
Sources/HorionKit   Logic without UI (Foundation, plus CryptoKit for PKCE): models (attendees, replies, reminders, call links),
                     week math (locale first weekday), overlap + all-day layout (OverlapV11: the v11 cascade the grid uses;
                     OverlapV5: the v4 layout with "+N" groups, kept with its golden test), go-to-date parser, command registry
                     + fuzzy filter, upcoming grouping, meeting notification rules, duration/recurrence text, search, shortcut
                     resolver, EventKit mapping decisions, the Google API types. Tests in Tests/HorionKitTests.
Sources/Horion      SwiftUI + AppKit shell. AppModel (@Observable @MainActor) owns state and caches layouts; views are thin bindings.
  Model/             AppModel and its extensions, key routing, settings, launch options, global shortcuts.
  Store/             CalendarStore (protocol), EventKitStore, GoogleStore, CompositeStore, DemoStore and its demo weeks.
  Services/          Google sign-in, Calendar and People API clients, Contacts, the fake Google server, the Calendr migration.
  Views/             Sidebar, header, grid, right column, command menu, settings, menu bar, meeting notifications. The event grid,
                     hour lines, day header row and mini calendar are Canvas/CoreGraphics. Theme.swift holds the colour tokens and
                     the v11 event recipe; Typeface.swift the type tokens (bundled Geist in Resources/Fonts).
  Headless/          --snapshot, --walkthrough, --perf drivers (offscreen window, video writer).
Tests/HorionTests   App-level tests on the demo week (model, gesture entry points, the v4 fixture against the mockup).
design/              The design system, the mockups of each design round, the icon and states.json.
```

Swift 6 toolchain, macOS 15+, no Xcode project. `HorionKit` uses the Swift 6 language mode; the app and its tests use Swift 5 mode. Logic goes into `HorionKit` first, with tests. Tests use Swift Testing (`import Testing`). Add tests for named failures with observable results, not tests that restate the implementation.

The demo data is the design/mockup-v4 week (`DemoDataV4`, `--demo`): Sam Rivera with three accounts (Personal, Family, Tasks and Running club; Work; Side project), Mon 28 Sep - Sun 4 Oct 2026, now Sun 4 Oct 15:10, 46 pt hours. It has overlapping evenings, invitations in every reply state, multi-day all-day events, tasks, guests (some named only in Contacts), Meet and Zoom calls, and eleven fictional teammates with busy blocks for Meet with. Every address uses a reserved example domain. Only that week has events; `--perf` adds 300 generated events a week.

## Setting up a Mac

What a new Mac needs before every script works. Each script names its own need when it fails.

- **Xcode** in `/Applications/Xcode.app` (Swift 6, Swift Testing). `verify.sh` uses it through `DEVELOPER_DIR`.
- **gh**, signed in to GitHub: PRs, CI logs and `scripts/pr-video.sh`.
- **ffmpeg** (`brew install ffmpeg`): `scripts/pr-video.sh`.
- **Pillow** for `python3` (`pip3 install Pillow`): the caption chips in `scripts/pr-video.sh` and `scripts/caption-video.py`. Without it, PR videos have no captions.
- **Glide** in `~/.local/bin` ([glide.dipxsy.app](https://glide.dipxsy.app)): `scripts/walkthrough-video.sh` only.
- **node**: `scripts/v5-tokens.js` (the design tokens from the v11 mockup).
- **cua-driver** in `~/.local/bin` ([quickstart](https://cua.ai/docs/cua-driver/quickstart)), then `cua-driver permissions grant`: `scripts/cua-check.sh`. Without it the script exits with 3.
- **`.env`** in the main checkout (its worktrees share it), gitignored: `HORION_GOOGLE_CLIENT_ID=<id>.apps.googleusercontent.com`. `scripts/build-app.sh` reads it when the variable is not already set; without either it prints a note and builds without Google sign-in.
- **Plane token** in `~/.plane_token` (or `$PLANE_TOKEN`): `scripts/ticket.py`.
- **Signing**: the agent Mac has no Developer ID certificate. Signed and notarized releases (`scripts/make-dmg.sh`) need a Mac with the Developer ID certificate in its keychain and a saved `notarytool` profile.

## Verify

```sh
scripts/verify.sh          # gates, build, tests, app bundle, walkthrough.mov + the tours, perf, launch time, DMG build + mount check
scripts/verify.sh --fast   # gates, build and tests only (what CI runs)
scripts/app.sh <flags>     # the built app, e.g. --walkthrough v4-d-3
scripts/cua-check.sh       # real key presses and clicks: global shortcuts, the real menu bar menu, a click on an event
```

CI runs `verify.sh --fast` on pull requests. It skips draft pull requests and pull requests that change only Markdown, `design/` or `artifacts/`.

- **Unit tests**: run through `scripts/verify.sh --fast` (HorionKit logic and the app model).
- **Walkthrough / E2E**: `--walkthrough --record artifacts/walkthrough.mov` is the end-to-end tour of the demo week (about a minute; `verify.sh` accepts 50-90 s), frames at 2x from the 1440x900 window, H.264, 60 fps, nothing drawn into the frames. It asserts every step: event detail and Going?, drag to create, resize, move and the undo pill, Delete and ⌘Z, the hour gutter, ⌘K go to date, T, / search, F Meet with, M/D/W, Settings and the menu bar. It writes `<file>.cursor.json` (cursor path and clicks in Glide's schema) and `<file>.captions.json` next to the video; the exit code is non-zero on any failure. While recording, the Motion tokens are stretched 24x and frames are placed on the timeline at wall-clock time / 24, so the video plays every animation at true speed. Keys and typing are real `NSEvent`s through `NSApp.sendEvent`. Grid gestures call `AppModel.gridMouseDown/Dragged/Up`, the functions the SwiftUI drag gesture calls.
- **Real input**: the tours cannot press a real global shortcut, open the real menu bar menu or click with the real mouse. `scripts/cua-check.sh` does that through cua-driver (about a minute, on this Mac's screen). Drags in the time grid are not driven with the real mouse.
- **Performance**: `--perf` navigates 50 weeks forward and 50 back with 300+ events per visible week and prints p50/p95 milliseconds per navigation for week and month, the week again with animations on, and cold launch. The gate: p95 under 16.7 ms per navigation and cold launch under 500 ms. `--demo --print-launch` prints launch-to-window time of the real app.
- **Design screenshots** (not a test): `scripts/designr-screenshots.sh --designr` renders every state in `design/states.json` offscreen into `artifacts/screenshots/`, for design rounds with the designr skill. It verifies nothing and is not part of `verify.sh` or CI. `swift scripts/render-mockup.swift` renders a mockup's scenes; `--eval "<js>"` prints a value from the mockup page (how `Tests/HorionKitTests/Fixtures/layout-v4.json` was made).

`scripts/walkthrough-video.sh` makes the polished video (`artifacts/walkthrough.mp4`): it records the tour, renders it with Glide (ink backdrop, rounded window, drawn cursor and click ripples, no zoom) and burns the caption chips in with `scripts/caption-video.py`. `scripts/pr-video.sh <tour>` records one tour and posts it on the pull request.

### Tours

`--walkthrough <tour>` runs one tour on demo data. The list comes from `Walkthrough.run` (`Sources/Horion/Headless/Walkthrough.swift`); `ReadmeTests` fails when they differ. `verify.sh` runs every tour except `all-day-drag` and `meeting-alerts`.

| Tour | What it shows |
|---|---|
| `e2e` | The end-to-end tour (the default) |
| `v4-a` | Design tokens, Segmented, key hints, dialog surfaces |
| `v4-b` | The data model: replies, call rows and Join |
| `v4-c-1` | Reply states on hover |
| `v4-c-2` | The v11 cascade |
| `v4-c-3` | The all-day mix: "+N more", expand, collapse |
| `v4-c-4` | Selection and the text rules of blocks |
| `v4-d-1` | Sidebar and search |
| `v4-d-2` | Today and Join |
| `v4-d-3` | The menu bar's Join rows |
| `v4-d-4` | Editor rows, title, reminders, calendar and colour |
| `v4-d-5` | Location, call link and replies |
| `v4-d-6` | Unsent changes and delete with guests |
| `v4-e-1` | Names from Contacts |
| `v4-e-2` | Settings → Contacts and Accounts |
| `v4-e-3` | A Google reply and a sent update (fake Google server) |
| `v4-e-4` | Google contacts as names and guest suggestions |
| `tab` | Tab and Shift-Tab through the new-event editor |
| `all-day-drag` | Making multi-day all-day events by dragging in the week |
| `meeting-alerts` | Meeting notifications: a reminder, Join, ⌃⌘J, close, the 1 min Join |

### Launch flags

`--demo`, `--now <time>` (Europe/Berlin, or ISO 8601 with an offset), `--snapshot <state> --out <png> [--size WxH]`, `--walkthrough [<tour>] [--record <mov>]`, `--draw-cursor` (the pointer in recorded frames, for PR videos), `--freeze-clock`, `--scale <n>`, `--fixture v4` (an old alias of `--demo`), `--fixture v11` (the neutral demo week of design/mockup-v11, Mon 2 - Sun 8 Nov 2026, now Wed 18:15, 44 pt hours; the `v11-week` and `v11-week-paper` snapshots use it), `--perf`, `--print-launch`, `--no-open-links` (Join shows a toast instead of opening the call; `scripts/cua-check.sh` uses it).

## Known gaps

- No check runs against a real Google, iCloud or CalDAV account. Tests use fixtures, fakes and the demo store.
- EventKit calendars cannot add guests, send replies or choose whether guests get an email. Google accounts connected in Settings and the demo store can.
- Existing all-day events cannot be dragged in the grid (use the right column). A drag across the all-day lane creates one.
- Tasks are plain events in their calendar; there is no completion state.
- The time zone is read at launch; changing it while running needs a relaunch.
- Search and the teammate list fetch a year each way on a background thread; visible-range fetches (a month plus a week either side) still run on the main thread.
- The DMG has no custom background.
- `artifacts/walkthrough.mov` and the design screenshots show fictional demo data only. The release and tag `v1.1.0` were deleted on 10 Dec 2026. `main`'s older history still holds the personal demo data that the fictional week replaced, among it one email address in two old test lines.
