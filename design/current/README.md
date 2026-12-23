# design/current: the app as it is now

`index.html` is ONE mockup of Horion as it is on `main`. Every visual change starts here (see `AGENTS.md`, "Visual change").
Open it from disk: `open design/current/index.html`. It reads the app's own font from `Sources/Horion/Resources/Fonts/`.

- Scenes: week, event panel, calendar menu, month, delete and edit a recurring event, menu bar menu, meeting notification, Settings. Dark and Paper.
- The data is the app's `--demo` week (Sun 4 Oct 2026, 15:10). The meeting notification uses the three calls of the app's `meeting-alerts` snapshot. All names and addresses are made up.
- Colours, sizes and the overlap and text rules are copied from the Swift code (`Theme.swift`, `OverlapV11`, `BlockText`).
- OUT OF DATE since 23 Dec 2026: the app has a new look and no left sidebar (HORION-65). The page still shows 10 Dec 2026 (HORION-36). Take the look from fresh `--snapshot` pictures until it is redrawn. Known differences: the "Last checked" list at the end of this file.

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

## Last checked: what still differs from the app

- Static: no hover, no clicks, no drags.
- Icons are drawn by hand and are close, not exact.
- Month: the order of the single-day all-day chips in a crowded day can differ.
- The menu bar scene: the window behind the menu is not dimmed as in the app.
- Settings: only the General page. The other pages, the command menu, search and the guest pickers are not in this mockup.
