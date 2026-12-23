# Findings: calendars that are missing or look odd (HORION-73)

- 2026-12-23 | health check | high | Google sync | a large account showed nothing until every calendar was read, and a stopped first sync started again from zero; calendars now arrive one by one and are kept, with 10 times fewer requests | fixed: yes
- 2026-12-23 | health check | high | Google sync | connecting Google hid macOS's copy of the account at once: an empty calendar during the first sync, and for good when offline | fixed: yes
- 2026-12-23 | health check | high | Google sync | a calendar shared by two accounts could be shown from the account that had not read it yet, so its events vanished | fixed: yes
- 2026-12-23 | health check | medium | Google sync | Google keeps the days of the first sync: after about two years no new days would have come | fixed: yes, all is read again every 90 days
- 2026-12-23 | health check | medium | Google sync | working locations ("Home", "Office") showed as an all-day event on each day | fixed: yes
- 2026-12-23 | health check | medium | Google sync | another person's private event showed as an untitled event of mine; it is "Busy" now | fixed: yes
- 2026-12-23 | health check | low | Google sync | a calendar without a name showed Google's internal id or nothing, one without a colour was black | fixed: yes
- 2026-12-23 | health check | low | Google sync | a network loss in the middle was shown as "2 calendars did not sync" | fixed: yes
- 2026-12-23 | health check | medium | Google sync | events older than about 13 months, and calendars shared as free/busy only, do not show | fixed: no: its own ticket HORION-76
- 2026-12-23 | health check | low | Google sync | no fault found: a calendar deleted or unticked at Google while Horion runs, a read-only or subscribed calendar | fixed: yes, nothing to do
- 2026-12-23 | review | high | Google sync | a first version hid another Google account of this Mac | fixed: yes, removed; an account whose main calendar was renamed at Google stays listed twice, its events show once
- 2026-12-23 | review | high | Google sync | one refused calendar would have kept all calendars listed twice | fixed: yes
- 2026-12-23 | review | medium | Google sync | the day of the full sync was not always saved, so a quiet account was read in full at each start | fixed: yes
- 2026-12-23 | review | medium | Google sync | a series made during the first sync showed its first date twice | fixed: yes
- 2026-12-23 | review | low | Google sync | one slow calendar was reported as no connection; the same loop stood in two places | fixed: yes
- 2026-12-23 | review | low | Google sync | the cache file is written once per calendar during a first sync | fixed: no, it runs off the main thread and only the first time
