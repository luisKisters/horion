# HORION-81, the month view as a place to work: findings

- 2026-12-23 | review | high | mouse wheel | a second notch of a smooth wheel while the first still moved could take the view back a day or week | fixed: yes, what the wheel turned is added up; test `aSecondNotchWhileTheFirstStillMovesGoesOnToo`
- 2026-12-23 | HORION-81 | medium | mouse wheel | one notch of a smooth wheel is less than half a day or week, so the view went back to where it was | fixed: yes; test `aSmallNotchOfASmoothWheelGoesOneOn`
- 2026-12-23 | review | medium | mouse wheel | a trackpad swipe just after the wheel left the wheel's old start behind | fixed: yes
- 2026-12-23 | review | medium | month view | an event held at the edge for 13 weeks or more was lost, because its day was no longer loaded | fixed: yes in the month; test `anEventCarriedMonthsAwayIsNotLost`. The week has the same limit after about 30 s at the edge
- 2026-12-23 | review | medium | month view | a drag went on behind the question about another event's guests | fixed: yes in the month; test `anUnsavedEventWithGuestsAsksBeforeAnotherOneIsDragged`. The week has the same fault in `GridInteraction.swift`, told to HORION-78
- 2026-12-23 | review | medium | month view | a dragged all-day event was not in sight on a day full of all-day events | fixed: yes; test `aBarIsInSightOnADayFullOfBars`. For an event with a time only the fill of the day shows there
- 2026-12-23 | review | low | month view | the copy cursor could stay after a drag with ⌥ | fixed: yes, seen in the code only
- 2026-12-23 | review | low | month view | a click that slipped 4 points did nothing | fixed: yes, under 12 points it is a click
- 2026-12-23 | review | low | month view | after a drop the hover colour could be on another event | fixed: yes
- 2026-12-23 | review | low | month view | every move of a drag laid out a week only to find the day | fixed: yes
- 2026-12-23 | review | low | demo data | a series made all-day for all events kept its time, or ended an hour early after the clocks change | fixed: yes; test `allEventsMadeAllDayKeepWholeDays`
- 2026-12-23 | review | low | month view | `monthHeld` repeats the dates of `gridMouseUp` | fixed: no, `GridInteraction.swift` is being changed in HORION-78; share it after that
