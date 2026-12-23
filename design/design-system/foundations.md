# Foundations
Values: `Sources/Horion/Views/Theme.swift`. Sizes are in points.

## Surfaces, text, lines
| Token | Dark | Light | Use |
|--|--|--|--|
| `window` | `#141416` | `#F2F2F3` | window surface, right column |
| `sheet` | `#1C1C1E` | `#FFFFFF` | the calendar |
| `raised` | `#262629` | `#FFFFFF`, 0.5 edge | fields, cards, menus, dialogs, toasts |
| `groupFill` | `#1F1F22` | `#F7F7F8` | a group of rows in a dialog |
| `fg` | `#EDEDED` | `#1A1A1A` | content |
| `fg2` | `#B8B8B8` | `#555555` | times, secondary rows, section labels |
| `fg3` | `#9A9A9A` | `#666666` | placeholders, hints |
| `fg4` | `#5C5C60` | `#B4B4B7` | disabled controls only |
| `selected`, `track` | `#2D2D31` | `#E6E6E8` | selected row, track of a segmented control |
| `thumb` | `#434348` | `#FFFFFF` | the chosen segment |
| `hair` | `#2A2A2D` | `#EBEBEC` | hour lines |
| `chip` | `#3A3A3E` | `#D4D4D6` | edge of floating surfaces; pills |
| `live` | `#FF6B5F` | `#C9372C` | now, and nothing else |
| `focus` | `#6E9BF5` | `#2F6BDC` | the 2 pt focus ring |

"Increase contrast" of macOS: `fg2` `#DCDCDC` / `#333335`, `fg3` `#C8C8CA` / `#434346` (7:1), `hair` `#4C4C51` / `#BBBBBF`, the edge of floating surfaces `#7E7E84` / `#7C7C81` (3:1), and Dark gets the 0.5 edge of raised things too.

Today's column is the sheet 4 % toward `fg`. Today's date and a switch that is on are `fg` with `sheet` on it.

A control asks its surface for the hover (`.shade(.window | .sheet | .raised)`): Dark `#232326` / `#262629` / `#313135`, Light `#EAEAEC` / `#F0F0F1` / `#F0F0F1`.

## Events
Only the hue of the calendar's colour is used, at a fixed lightness and chroma, so no calendar is louder than another and contrast never depends on the colour. A grey calendar (chroma under .03) keeps 12 % of the chroma.

| State | Dark | Light |
|--|--|--|
| At rest | `oklch(.38 .085 H)`, title `#F2F2F2`, time `#D2D2D2` | `oklch(.925 .05 H)`, `#1A1A1A`, `#4A4A4A` |
| Pointer on it | `oklch(.41 .09 H)` | `oklch(.90 .06 H)` |
| Selected | `oklch(.74 .13 H)`, text `#111111` | `oklch(.50 .15 H)`, text `#FFFFFF` |
| Past | `oklch(.31 .045 H)`, `#C2C2C2`, `#A6A6A6` | `oklch(.955 .014 H)`, `#505050`, `#666666` |
| Maybe | at rest, with 5 pt stripes `oklch(.44 .095 H)` | stripes `oklch(.88 .07 H)` |
| Not answered | no fill, 1 pt edge in the selected colour | same |
| Declined | no fill, faint edge, text 3, struck through | same |
| The calendar's dot | the selected colour | `oklch(.60 .16 H)` |

## Type
Geist, tabular figures for every time and count. **15 / 600** month title and panel title · **12 / 500** event title, dates, section labels, buttons · **12 / 400** rows and body · **11 / 400** times, hour labels, hints. Today's date 12 / 600.

Start times in a list have one column (`Fmt.timeColumn`): 36, or 52 on a 12-hour clock ("12:30 PM"). The hour gutter has room for five figures: "5 PM" on an hour, "5:15" in the pills (`Fmt.gutter`).

## Sizes
Header 48 · day header 36 · all-day chip 22 + 2 · hour gutter 52 · right column 300 · row 28 · field 32 · button 28 (32 over the full width) · icon button 28, 22 inside a row · dot 8. Icons are one set (`PanelIcon`, 1.4 stroke): 16 in headers and beside rows, 14 inside a row. Spacing 2, 4, 6, 8, 12, 16, 24.

## Corners
Inner corner = outer corner − gap, at least 4. Window 16 → 6 gap → sheet 10. Menu, dialog, toast 12 → 4 padding → row 8. Control, field, card 8 → 2 padding → segment 6. Icon button 6. Event 6. Marks (square, keycap, now pill) 4.

## Motion
120 ms for hover and fills, 200 ms for something that opens or changes, a spring (.32, no bounce) for things that settle. Reduce Motion: all at once.
