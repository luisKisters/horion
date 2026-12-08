# Horion v23: meeting alerts

The user said: "i just noticed that i think we dont have reminders, epecially not with a proper join button", "just meeting reminders having reminders for each event would be stupid … top right like with notion caleandr", "for each reminder that is set on a meeting an notification should pop up but for notifcations that are earlier than 5min before meeting srart having the join gmeet btn doesnt make sense really", then "make sure all this matches the design system … dont make too many options".

What the app does now: an event's reminders are read and written (EventKit alarms, the reminders row in `PanelDetailView.swift`), but nothing ever fires them. Join exists only in the right column's Up next (⌘J) and in the menu bar's Join rows.

This replaces the two earlier rounds, which were kept on the branch `backup/meeting-alerts-v20-rounds` (main already had its own `mockup-v20`, `v21` and `v22`). Open with `open design/mockup-v23/index.html`. The clock at the bottom left moves time.

Shots (recommended picks): `shots/early.png`, `soon.png`, `late.png`, `two.png`, `teams.png`, `paper-early.png`, `paper-soon.png`, `settings.png`.

## Locked from the user's words
- Which events alert: each reminder of an event with a call link (Meet, Zoom, Teams or another known host, from `CallLink`). Events without a call stay quiet. Declined calls never alert.
- When the card has Join: from 5 min before the start until 10 min after it. An earlier reminder has no Join. A reminder still on screen at 5 min before becomes the Join card.
- Where: top right, 8 under the menu bar and 12 from the screen edge, over every app and in full screen.

## In the design system (design-system/*.md, mockup-v21)
| Part | Spec |
|---|---|
| Surface | A floating surface, so the **Window** shade (`pop` = `bg`, Dark `#0B0B0C`, Paper `#FBFBFB`), radius 13, a 1 px `hairStrong` edge, `popShadow` (as menus, dialogs, toasts). Width 440, padding 12, cards 8 apart. |
| Colour | The calendar colour once: the 3 pt bar of the right column's lead card, in the calendar mark. |
| Title | `heading` 12 / 600 `fg1` (as the lead card's title), one line, cut with … |
| Meta | `small` 11 `fg2`, tabular: countdown · start–end (· tool on a reminder, · not answered). The countdown is `live` 500 on the Join card ("in 1 min", "now", "started 4 min ago"), `fg2` on an earlier reminder. `live` is the token for countdowns. |
| Join | **Primary** button, 26 high, radius 9, 12 / 600 `onAccent`, the tool's logo, "Join Google Meet". Keycap ⌃⌘J on the top card only, in the on-filled style (no fill, edge `onAccent` 30 %, key 62 %), one cap for the shortcut. |
| Close | Ghost icon button 26, radius 7, `fg3` → Window hover (`#1C1C1C` / `#EEEEEE`) + `fg1`. Esc closes the top card. |
| Two calls | One card each, the soonest on top; ⌃⌘J joins the top one. |
| Settings | A Window pane with an Inset group; the segmented control per components.md (selected `raised`, `fg1` 500, 1 px `segRing`). |

Sizes in view: 12 and 11. Weights 400, 500, 600. No colour other than the calendar bar, `live` and the call logos.

Chosen without a decision (say if you want options): the card layout (title left, Join right, like Notion), one card per call when two start together, invitations not answered also alert ("not answered" in the meta).

## Round 1 (locked)
- A reminder more than 5 min before: the same card, without Join (a click opens the event).
- Next to Join: only Join and ✕. No split menu.
- A Join card when no reminder is that close: yes, 1 min before.

## Round 2 (locked): the Join shortcut
The user said: "im not quite sure about the shortcut, cuz this would need to be a global shortcut then and cmd shift j is most likely not global right?"

Right: an app shortcut only reaches Horion when it is in front, so the card's key must be a system-wide hot key. Horion already has two (`MenuBarHotKey`, Carbon, no Accessibility permission, recorded in Settings → Shortcuts: ⌥⌘C menu, ⌥⌘H window). A system-wide key takes the key from every app, and ⌘⇧J is Chrome's Downloads.

The user picked ⌃⌘J. It is a Carbon hot key like the other two, registered only while a Join card is on screen (5 min before to 10 min after), so other apps keep ⌃⌘J the rest of the time. It joins the top card, can be changed or turned off in Settings → Shortcuts, and is shown as one keycap on the top card.

The tasteskill design read was not available (not installed); the read and dials in the mockup are mine.
