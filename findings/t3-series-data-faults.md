# Data faults from the last review of #125: findings

- 2026-12-25 | review | high | macOS calendars | "Change all", another calendar or a new repeat rule for all events gave every event the length of the opened day, also when only that day had been made longer | fixed: yes, in the rule for moving a series, with a test; not tried with a real calendar
- 2026-12-25 | review | high | Google sync | A guest added or removed for all events, or from this one on, sent the guest list of the opened day: who could not come once was declined for every event, who came once was invited to all | fixed: yes, the change goes onto the series' own list; test `guestsOfOneDayStayThatDaysGuests`
- 2026-12-25 | review | medium | recurring events | A new time of day for all events did not move the end of the rule: after "This and following" the old part could get one event more, other series lost their last one | fixed: yes, with a test
- 2026-12-25 | missed by check | high | recurring events | The three faults above | why: no test gave one day of a series its own length or guests before it changed all events, and the tests of the end moved only days
- 2026-12-25 | review | medium | repeat | "Monthly on day 19" chosen on 19 October for all events repeats on the day the series began | fixed: no, needs its own ticket
- 2026-12-25 | review | medium | undo | Undo of a sent change to an event with guests puts the time back without a word to the guests or to the user | fixed: no, needs its own ticket
- 2026-12-25 | review | medium | macOS calendars | Undo of "Change all" also takes back words changed on another device since | fixed: no, needs its own ticket
- 2026-12-25 | review | medium | recurring events | First version: a series cut in two and then made all day got one event back | fixed: yes, before the PR, in the same test
- 2026-12-25 | review | low | Google sync | First version sent guests without a mail address back, which Google may refuse, and repeated `mergedGuests` | fixed: yes, before the PR
- 2026-12-25 | review | medium | recurring events | "This and following" still begins with the opened day as it is: made longer or moved alone, the new series is that too, also when only words were changed | fixed: no, Google's own calendar seems to do the same; for Luis to decide
- 2026-12-25 | review | low | recurring events | A new rule and a new time in one edit keep the old end of the rule | fixed: no, rare and older than this change
- 2026-12-25 | review | low | recurring events | An overnight series whose first night is the one when the clocks change gets that night's 9 hours for all when it is moved | fixed: yes, after CodeRabbit named it too, with a test
- 2027-01-01 | review | high | recurring events | A series cut by "This and following" got its removed event back when a day was moved for all events: with several weekdays, by months and by years | fixed: yes, the end goes to the last event the series had; a test tries every move of two weekdays against every end in a week
- 2027-01-01 | review | medium | recurring events | Moved onto the night when the clocks change, all events got that night's length | fixed: yes, with a test
- 2027-01-01 | review | medium | recurring events | An all-day series that gets a time kept an end without a time and could lose its last event | fixed: yes, with a test
- 2027-01-01 | review | medium | recurring events | One day made all-day alone and then moved for all events makes the whole series all-day | fixed: no, rare, can be undone; needs its own ticket
