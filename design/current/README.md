# design/current: the app as it is now

`index.html` is ONE mockup of Horion as it is now. Every visual change starts here (see `AGENTS.md`, "Visual change").
Open it from disk: `open design/current/index.html`. It reads the app's own font from `Sources/Horion/Resources/Fonts/`.

- Scenes: week, month, an open and a new event, the calendar and "…" menus, search, command menu, calendars, delete and edit a recurring event, toast, the three pages of Settings, first launch, menu bar menu, meeting notification. Dark and Light.
- The data is the app's `--demo` week (Sun 4 Oct 2026, 15:10). The meeting notification uses the three calls of the app's `meeting-alerts` snapshot. All names and addresses are made up.
- Colours, sizes, icons and the overlap, month and text rules are copied from the Swift code (`Theme.swift`, `PanelIcon`, `OverlapV11`, `MonthLayout`, `BlockText`).

## How to update it

1. A design round makes its own `design/mockup-vN/index.html` and `DECISIONS.md` (the designr skill).
2. The PR that builds the round also updates `index.html` here, so it shows the app as it is after that PR.
3. The same PR deletes the round's HTML and pictures. Only `design/mockup-vN/DECISIONS.md` stays.
4. Compare by eye: `scripts/designr-screenshots.sh --designr` renders the app's states into `artifacts/screenshots/`.
   `swift scripts/render-mockup.swift` renders the scenes named in `design/states.json` into `design/current/shots/` (ignored by git).

NO machine compares the app with this mockup. A test reads only the demo week tables (`RAW`, `RAW_AD`) in `index.html`:
keep their format.

## Where the rules are

- `design/design-system/`: the rules and tokens (colours, type, sizes, components).
- `design/mockup-*/DECISIONS.md`, `design/call-link/DECISIONS.md`, `design/menubar-v2/DECISIONS.md`: what each round decided.
- `design/history/`: old design docs, for history only.

## Last checked (23 Dec 2026): what still differs from the app

- Static: no hover, no clicks, no drags.
- The browser sets the font a little wider: a cut title can end one letter earlier.
- Month: the order of the single-day all-day chips in a crowded day can differ.
- Not in it: day view and 2 to 9 days, the date, time, time zone, repeat and guest menus, a 12-hour clock, "Increase contrast", a narrow window.
