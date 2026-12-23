> **History only.** Replaced by `design/current/` (the app as it is now) and `design/design-system/` (rules and tokens). Moved here on 10 Dec 2026 (HORION-36). Paths in this file may no longer exist.

# Locked designs: what to build (v3, superseded by v4)

> **The look since 23 December 2026 is in `design/design-system/`** (HORION-69: graphite and white, no bars, a selected event is solid).
> It replaces the colours, corners and sizes below and in every mockup.

> **Superseded (2026-11-20) by `design/mockup-v11/DECISIONS.md` and `design/design-system/`** (round h lock: R10 · Mine, three sizes 15 / 12 / 11, Dark + derived Paper). Kept for history.


> **Superseded.** The design to build is v4: `design/mockup-v4/DECISIONS.md` (the decisions) and `design/mockup-v4/index.html`
> (the mockup, with its `LOCKED` picks and the `.ds` design system). The order of authority is DECISIONS.md, then the mockup-v4
> picks and CSS, then README, then this file, then SPEC (`design/mockup-v4/IMPLEMENTATION-PLAN.md` section 2). This file stays as
> the record of the v3 decisions (1 October 2026); the v3 mockup it was locked from is no longer in the repository (see git history).

Locked by the owner on 1 October 2026 from the v3 mockup. One chosen design per element. Every other
fassung in the mockup was reference only. Where this table and the mockup disagreed, the
mockup won. `design/DESIGN.md` (v2) is superseded wherever it disagrees with this file.

The mockup opens on the locked design. The first option of every element in the picker is the locked one.

## Window

| Area | Element | Locked | Swift target | Notes |
|---|---|---|---|---|
| System | Accent | **None, ink only** | `Theme.act` | Selection and today are inverted ink. The only colours are calendar colours and `live` red for now. |
| System | Typeface | **Instrument Sans** | `Font.cal*` | Bundled (OFL). Tabular figures for every time. The v2 mono-is-machine rule is retired. |
| System | Corners | **Soft** | `Layout.radius*` | Events 6, controls 7, rows 7, surfaces 12. |
| Frame | Header | **Title left, controls right** | `CenterView.swift` | 60 pt. Month 22 pt, year in haze, week number as plain text. Right: view switch, arrows around Today, search. |
| Frame | View switch | **Text tabs** | `CenterView.swift` | Three words, no container. Active: ink, 600, 1.5 pt rule. |
| Frame | Day header | **Inline** | `TimeGridView.swift` | "Tue 29" on one line, 38 pt row, text 11 pt into the column. |
| Frame | Today marker | **Numeral pill** | `TimeGridView.swift` | Inverted pill around the numeral. No column tint. |
| Sidebar | Contents | **Month and calendars** | `SidebarView.swift` | 236 pt. Settings row at the foot. Scheduling and Meet with live in the command menu. |
| Sidebar | Mini month | **Numerals only** | `SidebarView.swift` | Week numbers are a setting, off by default (see Settings). No load marks. |
| Sidebar | Calendar list | **Checkboxes** | `SidebarView.swift` | Coloured 14 pt checkbox, every calendar listed under its account. |
| Grid | Event block | **Tint and bar** | `EventsCanvas.swift` | Colour at 16 percent, 3 pt inset bar. Title and time only; no place in the week view. |
| Grid | Hour scale | **Fit, then yours** | `TimeGridView.swift` | See "Hour scale" below. |
| Grid | Now marker | **Line and time** | `TimeGridView.swift` | 2 pt with a dot in today's column, 1 pt at 30 percent across the week, time pill in the gutter. The nearest hour label gives way. |
| Event | Where it opens | **Right panel** | `RightPanelView.swift` | See "The right column" below. |
| Event | Field layout | **Icon rows** | `RightPanelView.swift` | Only fields that have a value. Empty ones are "add" chips: Place, Guests, Video call, Notes. |
| Event | Creating | **Full detail** | `GridInteraction.swift` | Drag, double-click or C: dashed block on the grid, the panel in edit with the title focused. Return saves, Esc discards. |
| Event | Nothing selected | **Today column** | `RightPanelView.swift` | Now (with time left), Up next (with countdown), Later. |
| Command | Command menu | **Centred** | `Overlays.swift` | 620 pt, over a scrim. One field for commands, events and dates. |
| Command | Result rows | **Leading icons** | `Overlays.swift` | 16 pt icon, section labels, keycaps on the right. |
| Command | Undo | **Pill** | `Overlays.swift` | Bottom centre of the grid, six seconds, after move, resize and delete. Creating is silent. |

## Decisions that came out of the review notes

### Hour scale: fit is the focus, not a cage
- A week (or day) opens with its first to last event filling the grid. That sets the opening hour height and scroll position.
- The canvas is always all 24 hours. Scrolling reaches the hours outside the fit.
- The hour gutter is a zoom handle: drag down for taller hours, up for shorter (20 to 150 pt per hour). The hour under the pointer stays put.
- Double-click the gutter, or Settings > Hour height > Fit again, returns to the fit.
- A hand-set height carries to other weeks. A fitted period keeps the range it opened with, so editing never rescales the grid under the pointer.

### The right column: one width
- 320 pt, always present. Today, an event, and a new event swap inside it with a 180 ms fade. The grid never changes width.

### Settings (new)
- Opens from the sidebar foot, Cmd-comma, and the command menu.
- Appearance (Ink, Paper), Show week numbers (off), New events last (30 min, 45 min, 1 hour), Hour height (Fit again), Show in the menu bar (Title and countdown, Countdown, Icon only).

### Tasks: an ordinary calendar for now
- The Tasks calendar is a calendar like any other. Its entries are events: no checkboxes, no capsules, no lane, titles shown as they arrive ("[P1] Water the plants").
- The three task treatments explored in the mockup (own lane, margin ticks, capsules) are parked, not locked and not declined. They return with a TickTick integration, which is not scheduled.
- In the app this means removing the `[P1]` / "Tasks" calendar special-casing (`EventKind.task`, task capsules, the local "done" marker).

### Overlapping events: cascade
- An event reaches across later columns unless something there starts inside its own head (title and time). A 15 minute event an hour into a lecture sits on the lecture's right half, cut out with the window colour, and the lecture keeps its full width. Events that start together split the column.
- No block lies on a title (HORION-75, 23 Dec 2026). A title goes around the block beside it, over up to three lines in a narrow space. When there is no room for the title and the time, the time goes. Cut text always ends in "…".

## Menu bar: locked in design/menubar-v2

`design/menubar-v2/index.html` and its `DECISIONS.md` are the spec for the menu bar menu (21 November 2026). They replace the v3 proposal and the v4 two-line rows. The v4 pick "Call logo and Join" stays.
Rows are custom views: bar, start time, title cut at 220 pt, a camera or people icon for a call or guests, and a submenu arrow at the right edge (23 Nov 2026, owner request). Today's timed rows with a call show a Join pill with the call logo instead of the icon.
Every row has a menu (Join, Going?, Email where they apply, then Copy details and Show in Horion).
Today and tomorrow are listed in full, and the day after is one fold row. An "N more" fold appears only when the menu would be taller than half the screen.
The same event in two calendars is one row with a two-colour bar. The countdown appears once, in the "Now" line, and is never red. Shortcuts: ⌘, and ⌘Q, and in a row's menu ⌘J Join, ⌘E Email, ⌘C Copy details, ⌘O Show in Horion. They act on the highlighted row.
Global keys (24 Nov 2026, replacing ⌃⌘K, which Notion Calendar uses): ⌥⌘C opens the menu and closes it again, ⌥⌘H shows or hides Horion. Both can be changed or turned off in Settings → Shortcuts.
Keys: Down and Up start at the first and last event, and Return opens the highlighted event.
Already done in the app: the "Start transcription" button is removed from the menu bar popover.

## All-day lane: locked in design/mockup-v19 (24 Nov 2026)
- One click on empty all-day space (a gap or the create strip) or on a day's date starts an all-day event on that day. The date no longer opens day view.
- All-day chips end before the grid's create strip on their last day, like timed blocks. Free space has no hover state.
- A week with no all-day events keeps one empty 30 pt row with the "all-day" label.

## Event panel: only what the event has (HORION-71, 23 Dec 2026)

- A row exists only when it holds a value. Order: title, time, Going?, call, location, guests, repeat, notes, reminder, busy or free, visibility.
- Going? only for an invitation from someone else. The reminder only when it differs from the calendar's own. "Free" on a timed event, "Busy" on an all-day one, and a visibility other than Default get a row.
- What is missing is one line of 28 pt icon buttons under the rows: guests, call, location, repeat, notes. A click brings the row with the keyboard in it. The word ("Add location") shows under a button at once, on hover or with the keyboard on it. An event with guests has a "+" in its guest row.
- The "…" menu holds the rare options with their values: Duplicate, Copy, Email guests, Show as, Visibility, Reminder, Colour, Delete event.
- The calendar is the 10 pt dot before the title. The All day switch is in the date's menu, which the length ("1 h", "All day") opens too.
- Lines: icons at 16, text at 44, everything ends 16 before the edge. A guest's reply is at the right edge. Six guests at most, else five and "N more".
- Guests get an email only by choice. A new event with guests asks when it is left or saved with Return: Keep editing, Save without sending, Send invite. Deleting an event with guests asks the same way.

## Not designed in v3

The no-calendar-access empty state and recurrence editing are unchanged from v2.

## Call link (design/call-link, rounds 3 and 4, 21 Nov 2026)

- Join is the filled ink button, both in the event (32 pt) and on the Now / Up next card (30 pt). It has an act fill, onAct 600 text, the tool logo and "Join Google Meet".
- The ⌘ and J keycaps are separate 18 pt caps in an onAct tint. This replaces the calm v11 Join at the owner's request ("i like ours way more").
- Copy on the link row is a small 22 pt icon in fg3 on the right, always shown. Hovering shows a "Copy link" tip above it. A click copies the plain link, and the icon turns into a check with the tip "Copied" for 1.5 s. There is no toast.
- On the Up next / Now card, the same Copy sits beside the wide Join.
- Round 4 (21 Nov 2026): the link sits on the camera row in fg text, click to edit, with ✕ (Remove call) and Copy always shown on the right. The wide Join is under it, its contents centred.
- On the Up next / Now card, Join runs from the card's left edge (the "Up next" label), not from the title.
- Snapshot states: `call-link`, `call-link-card`.

## Verifying an implementation

During a designr round, render the mockup scenes with `swift scripts/render-mockup.swift` and the app states with
`scripts/designr-screenshots.sh --designr` (see `design/states.json`), and look at them side by side. This is a design tool,
not a test: `scripts/verify.sh` verifies the app.

## One sheet, one column: HORION-70 (23 Dec 2026)
- There is no left sidebar. The calendar is one rounded sheet (radius 10, 6 pt from the window edge) with the header and the traffic lights in it.
- The one column (300 pt) lies on the window without a card: search, the agenda (Now, Next, Later, Tomorrow), the small month, Calendars.
- Only the event that runs now is a card, with Join. The next one gets its card and Join 15 minutes before it starts.
- Calendars opens a list with a tick for each calendar and a Settings row.
- A closed column opens for an event or the search and closes again with it. Under 980 pt window width the column lies over the sheet. The smallest window is 900 x 600.
- This replaces the Sidebar rows and "The right column: one width" above.

## Column modes, keys and the grid cursor: HORION-70 (23 Dec 2026)
- The column shows one thing: the agenda, the search or one event. Esc closes it in one press, and nothing older comes back.
- Esc, Return, Tab and the arrows follow one table (`HorionKit/KeyStates.swift`). ← and → no longer page; J and K do.
- The cursor is a 1.5 pt outline (text 1 at 60 %, radius 6) around half an hour, with its time in the gutter. A click on empty grid or an arrow key places it, Shift with ↑ ↓ makes it longer, Return makes an event there. In month view it is around a day.
- In the search ↑ ↓ move the highlight and the calendar goes along; Return stays there, Esc goes back to where the calendar was. The next event that is not over is highlighted first.
- Return in a one-line field of an event leaves the field; it used to go to the next field (Tab does that).
- A saved new event stays open. A discarded one can come back: "Discarded · Undo".
- The Calendars row says "Syncing…" only for a new account and "Not up to date" when a sync failed; the list says why and has "Try again".

## Week and day view: one endless strip of days, HORION-72 (23 Dec 2026)
- Two fingers sideways push the days along, 1:1 with the fingers; the strip comes to rest on a whole day. A flick goes on for its own speed × 0.25 s, at most 14 days. J, K, T, the arrows and the buttons move the same strip. A jump of more than 14 days fades.
- The first of a month has a 1 pt line (text 3 at 60 %) from the date down to the last hour, and its date reads "Oct 1" in 600. The title and the mini month show the month that most of the days on screen are in.
- The hour height and the time of day stay as they are when the days move. They used to be fitted again for every week.
- All-day events keep their row while the strip moves and close up when it rests. The title of a long one stays in view.
- An event held within 32 pt of the left or right edge moves the strip a day every 0.35 s. An event can be dragged from the grid into the all-day lane and back.
- The now line is on today only (1 pt, a 6 pt dot). Keys 2 to 9 show that many days. Saturday and Sunday can be hidden.

## Month view: an endless column of weeks, HORION-72 (23 Dec 2026)
- Six weeks of the same height. Two fingers up and down move them 1:1; they come to rest on a week. J and K go to the first week of the next or last month.
- The line where a month begins (text 3 at 60 %) runs over the first and the days after it, down the left side of the first, and on under the last days of the month before. The first reads "November 1" in 600, "Nov 1" in a narrow column. No day is dimmed. There are no lines between the days of a week.
- The title is the month of the Thursday in the third row.
- A timed event of 24 h or more is one bar, as in the week.
- The now line (day and week) is 2 pt with an 8 pt dot, on whole pixels.
