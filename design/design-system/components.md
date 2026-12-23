# Components
Sizes are in points, colours are the tokens of `foundations.md`.

## Event block (`EventPainter`)
- One fill, corner 6. Padding 4 at the top, 8 left and right. Title 12 / 500, time 11 below it.
- Two lines from 34 high. Below that one line; the time follows the title from 120 wide.
- A block on another block is cut out of it by 1.5 in the sheet colour.
- A new event is a dashed outline on a light wash.
- An all-day chip is the same block, 22 high, on one line.

## All-day row, number of days
- A chip starts and ends where the blocks below it do. Both ends can be pulled (6 wide, the pointer shows it); at least one day stays.
- Dropped into the hours an all-day event is as long as it was before it was all day, else as long as a new event. Dropped into the row a timed event is all day.
- Keys 2 to 9 start with the open event, else the day under the cursor, else today when it is on screen, else the first day on screen. W goes back to the week.
- A day is at least 80 wide: a narrower window shows fewer days than chosen, and all of them again when there is room. The week is always whole.
- With one day on screen today has no tint.

## Buttons (`HButton`, `.buttonFace`)
| Kind | Look | Use |
|--|--|--|
| primary | the key finish (`KeyFace`): nearly white in Dark, charcoal in Light, lit from above | one per place, always the rightmost |
| secondary | a neutral fill one step above its surface; a 0.5 edge in Light only | the other choices |
| ghost | text only, its surface's hover | Discard |
| danger | red `#C9372C`, white text | only to confirm a delete |

28 high, 32 over the full width, corner 8, 12 left and right. Disabled: text `fg4`.

A brand's mark stands before the words (`mark`: Google, a call's logo), 16 high. An icon button (`IconButton`) is 28 with a 16 icon, or 22 with 14 inside a row, and always has a name.

## Other controls
- Focus: one blue ring of 2 (`focusRing`). 1 outside a button or switch; on the edge of a field, and of a row where its hover fill is.
- Segmented control: 28 high, `track` with 2 padding, the chosen segment raised on it.
- Switch: 26 × 16, `fg` when on, grey when off, no edge.
- Keycap: 16 high, `track` fill, no edge; one cap per shortcut, 4 apart. Every shortcut shown beside its action is one, also in menus. On a primary button a 10 % tint of its label.
- Field: 32 high, `raised`, corner 8 (`card()`, as the column's cards).

## Floating surfaces (`.surface()`)
`raised`, corner 12, a 0.5 edge, one shadow. A menu has 4 padding and rows of 28 with corner 8 and content 8 in (`menuRow`); only the command menu, a search with a big field, has rows of 32 and content 12 in. Its headings are section labels, an account is its full address. Where a list goes on, its rows fade out over 8 (`softEnds`), never cut through a line. One row is highlighted at a time: the pointer moves the keyboard's row. Toast: 40 high, at most 480 wide, 16 above the bottom; a long title loses its middle.

## Event panel (`PanelDetailView`)
- On a 12-hour clock the times stand on a line of their own under the date.
- An event shows only the rows that hold a value. What is missing is one strip of 28 icon buttons under them; the word shows on hover or with the keyboard on it.
- A new event names what is missing: a row each with icon and name in `fg3` (Video call, Place, Guests, Repeat, Notes), where the filled row will stand. No strip.
- An all-day event shows its first and its last day, each with the small month under it. The first day moves the event, the last one changes its length.
- A title wraps, up to five lines. Notes show as text with their links, never HTML tags. A lock beside the title says why an event cannot be changed.
- Words, colour or reminders changed in one of a series: "Only this event changed" with "Change all". A change of time asks first.
- A new event has a row with the calendar's dot and name under the time when there is more than one calendar to choose from.
- A day or time read from a new event's title is one line under it: 11 / `fg2`, "Tue 5 Nov, 13:00–14:00" and the Return keycap. Return or a click takes it, Esc refuses it. While it shows, Save and Discard have no keycaps. It never shows for a maybe.

## Dialogs (`SheetFrame`)
24 left, right and at the bottom, 16 above the title row of 28. Buttons at the bottom right; the main one is last, red when it deletes. The x ends where the content ends.

## Month
Number, dot, title and "+3 more" start 11 in from the day's edge. Under 120 wide a day shows titles without times.
Lines start 30 under the day's top edge and are 20 to 22 high with their gap of 2: as high as fills the day, so "+3 more" stands only where not one more line fits. Past events and numbers are dimmed, today's number is filled, the days to come have full ink.
A dragged event shows at the place it would get, in its solid colour, and its day has the hover fill. On a full day it takes the last line, so it stays in sight.

## Meeting notification
340 wide, 12 from the right edge of the screen, 8 under the menu bar. The event's dot, title, time left and start; ✕, then Join on the right.

## Menu bar menu
A system menu with our rows: the event's dot (its own colour, or its calendar's), a ring when tentative, two halves for two calendars; start, title, Join on today's calls.

## Settings (`AppModel.settingsForm`, `SettingsSheet`)
A dialog 600 wide and as high as its page (at most 720, the top edge stays) with three pages behind one segmented control: General, Calendars, Shortcuts. Rows are 40 high (calendars 32) in groups on `groupFill`: the name on the left, the control on the right, an explanation only where the name is not enough. Tab and the arrows reach every control; the focus ring shows where the keyboard is.
