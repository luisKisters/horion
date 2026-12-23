# HORION-68: checks for replies, times, the column, a narrow window and Esc

- 2026-12-23 | missed by check | medium | event panel | after a day or a time was picked from its list, another click on the same field did not open the list again: it opened only when the field got the keyboard, and the field had never lost it (the check `date-and-time` found it; the tests drove the keyboard only) | fixed: yes, with a test
- 2026-12-23 | health check | medium | scripts | a macOS banner over the top right of the window took a click that was meant for Horion, and opened System Settings on the MacBook Air; the runner cannot see banners | fixed: yes, the checks start Horion left of that corner
- 2026-12-23 | health check | medium | scripts | behind an open list or dialog the events have no names since HORION-85 (modal for VoiceOver, as it should be), so "is gone" proved nothing there: `settings` and the first version of `column` tested it that way | fixed: yes, they close it before they look
- 2026-12-23 | review | medium | scripts | seven expectations were true before the action or could not fail | fixed: yes
- 2026-12-23 | health check | low | tests | the unit tests leave hundreds of settings files named horion.test.<id> on the Mac they run on | fixed: no: outside this ticket, reported in the PR
