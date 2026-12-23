# Findings: onboarding and calendars that show (HORION-73)

- 2026-12-23 | health check | high | Google calendars | Google leaves `selected` out for an unticked calendar; Horion read that as ticked and showed it | fixed: yes
- 2026-12-23 | missed by check | high | Google calendars | a calendar that two connected accounts have drew every event twice. The tests only ever connected one account | fixed: yes
- 2026-12-23 | health check | high | Google calendars | macOS names a Google account "Google", not after its address: its calendars were listed twice | fixed: yes
- 2026-12-23 | health check | medium | Google calendars | a changed occurrence has another id in EventKit ("/RID="), so it showed next to Google's | fixed: yes
- 2026-12-23 | health check | medium | event create | a new event could go to a hidden calendar and vanish on save | fixed: yes
- 2026-12-23 | health check | medium | Google sign-in | a closed browser tab left "Connecting" with no way to cancel; errors showed Swift text | fixed: yes
- 2026-12-23 | review | high | onboarding | existing users could lose the calendars of this Mac when a new build lost the macOS permission | fixed: yes
- 2026-12-23 | review | high | invitations | Yes, Maybe, No did nothing for an invitation outside the loaded weeks | fixed: yes
- 2026-12-23 | review | high | invitations | No on one moved date declined the whole series | fixed: yes
- 2026-12-23 | review | medium | invitations | invitations of a person who shares their calendar were offered as mine | fixed: yes
- 2026-12-23 | review | medium | Google calendars | a shared calendar hidden by hand in one account would have vanished; the kept copy could be the signed-out account's; its hidden copy still hid Mac events | fixed: yes
- 2026-12-23 | review | low | onboarding | "You're set" could appear long after a cancelled sign-in; a failed write was shown as a failed sync | fixed: yes
- 2026-12-23 | review | low | onboarding | `found` was optional without need, two functions had one caller or an unread result | fixed: yes
