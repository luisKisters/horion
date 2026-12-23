# Horion design system
The look of Horion since 23 December 2026 (HORION-69): soft graphite in Dark, a white sheet in Light, clear event colours, no bars.

- `foundations.md`: colours, events, type, sizes, corners, motion.
- `components.md`: buttons, controls, menus, event blocks, notification.

The values live in the code and nowhere else twice: `Sources/Horion/Views/Theme.swift` (colours, sizes, corners, motion), `Typeface.swift` (type), `Sources/HorionKit/BlockText.swift` (text in an event block). `Tests/HorionTests/LookTests.swift` checks every text and background pair for 4.5:1 in both looks and every hue. When a file here and the code disagree, the code wins: fix the file.

The older rounds (the `DECISIONS.md` in `design/mockup-*`, and `design/history/`) are history; their pictures and pages are in git history.

## Principles
1. The calendar is the app: one sheet on a quiet window. No second card, no pane lines, no day dividers.
2. Colour means calendar. The rest is neutral; red is only for now, blue only for the keyboard's focus ring.
3. The selected event is the one loud thing: it turns into the solid calendar colour. No ring, no bar.
4. Text is neutral and never dimmed with opacity. Three greys, each readable on every surface.
5. One size, one corner and one hover for each kind of control.
6. Show what matters now. A value that is at its default is not shown.
