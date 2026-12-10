# Horion design system
The design system for Horion, the native macOS calendar client (SwiftUI + CoreGraphics). It covers Dark and Paper. Every value comes from the locked v11 mockup (round h, 2026-11-20).

## Sources
- `design/current/`: the mockup of the app as it is now.
- This folder: the rules and tokens. `README.md` (this file), `foundations.md`, `components.md`.
- The `DECISIONS.md` of each round in `design/mockup-*/`, `design/call-link/` and `design/menubar-v2/`: what was picked, and why.

The v11 colours: `Tests/HorionTests/PaletteV5Tests.swift` holds them. `node scripts/v5-tokens.js --swift` prints them again from the three v11 mockup files in `Tests/Fixtures/v11-colours/`.
Old design docs are in `design/history/`. The old mockups are in git history (removed on 10 Dec 2026).

## Principles
1. Use 3 text sizes only: **15** (month title), **12** (everything you read: events, rows, headings, labels) and **11** (times, hour labels, mini-month days, small labels). Weights and colours rank the text, not extra sizes.
2. Use 3 weights only: 400, 500 and 600. Reserve 600 for the month title and today's date. Geist is the only face (locked 2026-11-20); the app must bundle it.
3. Colour means calendar. Each event shows its colour once, as a 3.5 px bar plus a light tint. The chrome is neutral grey with no hue. The only other colours are live red (now) and focus blue.
4. Every text pair meets the contrast floors (Dark and Paper): `Contrast` in `Theme.swift`, checked by `PaletteV5Tests` and `ContrastSystemTests`. Text colours on event fills are fitted per fill, never dimmed with opacity.
5. Each event block uses one padding. When title and time do not both fit, the time moves inline after the title. Glyphs are never cut.
6. Text in the all-day lane, the events and the sidebar rows starts on shared edges.
7. In Paper every calendar fill is at least ΔE_OK 7.5 from the canvas (Clear tint), so each calendar reads as its colour.
8. Chrome steps back. Sidebars are one surface step darker than the canvas (Dark) or a light grey (Paper). The only grid line that must stay visible is the hour line (≥ 1.15:1).

## Check
- Tests check the colour tokens, the event colours and the contrast floors: `PaletteV5Tests`, `ContrastSystemTests`, `TokenTests`.
- `scripts/verify.sh` checks that colours, type and radii come only from the tokens (the grep gates).
- NO machine compares the app with the mockup. `scripts/designr-screenshots.sh --designr` renders the app's states and `swift scripts/render-mockup.swift` renders the mockup scenes named in `design/states.json`, but nothing compares the two pictures. Your eyes on the screenshots in the PR are the only check of the look.

## Code map (token → Swift)
| Token group | File | Symbols |
| --- | --- | --- |
| Surfaces, text greys, live, hover, lines (Dark + Paper) | `Sources/Horion/Views/Theme.swift` | `InkRGB.dark`, `InkRGB.light`, `Theme.*` |
| Shades and what sits on them (hover, selected, edges, Secondary button), Primary hover, Danger fill | `Sources/Horion/Views/Theme.swift` | `Shade`, `ShadeInk`, `InkRGB.shadeInk`, `InkRGB.fitted`, `enum Contrast` |
| Buttons (Primary, Secondary, Ghost, Danger) | `Sources/Horion/Views/Components.swift` | `HButton`, `ButtonKind`, `ButtonColors`, `.buttonFace(_:)`; `Dim.button` 26 |
| Event colours and states | `Sources/Horion/Views/Theme.swift`, `EventViews.swift` | `EventRecipe`, `Palettes`, `BlockColors` |
| Event drawing (padding, bar, one-line rule) | `Sources/Horion/Views/EventsCanvas.swift`, `Sources/HorionKit/BlockText.swift` | `EventPainter`, `BlockText` |
| Font, text sizes and weights | `Sources/Horion/Views/Typeface.swift` | `Typeface`, `TypeSize`, the `Font` styles (`title15`, `text`, `small`, `event`) |
| Sizes, spacing, radii | `Sources/Horion/Views/Theme.swift` | `Dim`, `Space`, `Radius` |
